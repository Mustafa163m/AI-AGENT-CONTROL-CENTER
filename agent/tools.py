import base64
import ipaddress
import json
import re
import socket
import httpx
from urllib.parse import quote, urlparse
from .config import settings


def validate_public_url(url):
    parsed = urlparse(url)
    if parsed.scheme not in {"http", "https"} or not parsed.hostname:
        raise ValueError("Only absolute HTTP(S) URLs are allowed.")
    if parsed.hostname in {"localhost", "localhost.localdomain"} or parsed.hostname.endswith(".local"):
        raise ValueError("Local targets blocked.")
    try:
        for address in socket.getaddrinfo(parsed.hostname, None):
            if not ipaddress.ip_address(address[4][0]).is_global:
                raise ValueError("Private/reserved network blocked.")
    except socket.gaierror:
        pass
    return url


async def fetch_page(url):
    url = validate_public_url(url)
    async with httpx.AsyncClient(timeout=20, follow_redirects=False) as client:
        response = await client.get(url, headers={"User-Agent": "AgentControlCenter/0.2"})
        response.raise_for_status()
        if len(response.content) > 1_000_000:
            raise ValueError("Page too large.")
        return response.text[:settings.max_output]


async def search_web(query):
    if not settings.web_enabled or not settings.tavily_key:
        return "Web search disabled or TAVILY_API_KEY missing."
    async with httpx.AsyncClient(timeout=25) as client:
        response = await client.post(
            "https://api.tavily.com/search",
            json={"api_key": settings.tavily_key, "query": query, "max_results": 6},
        )
        response.raise_for_status()
        return str(response.json().get("results", []))[:settings.max_output]


def _github_args(raw):
    if isinstance(raw, dict):
        return raw
    try:
        value = json.loads(raw)
    except (TypeError, json.JSONDecodeError):
        value = {"repository": str(raw).strip()}
    if not isinstance(value, dict):
        raise ValueError("GitHub tool_input must be a JSON object.")
    return value


def _repo(args):
    repository = str(args.get("repository") or f"{args.get('owner', '')}/{args.get('repo', '')}").strip()
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("repository must be in owner/name format.")
    return repository


async def _github(method, path, payload=None, params=None):
    if not settings.github_token:
        return {"available": False, "message": "GitHub integration is not configured. Set GITHUB_TOKEN on the backend."}
    headers = {
        "Authorization": f"Bearer {settings.github_token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    async with httpx.AsyncClient(timeout=35, follow_redirects=False) as client:
        response = await client.request(
            method, settings.github_api_url + path, headers=headers, json=payload, params=params
        )
    if response.status_code >= 400:
        try:
            detail = response.json().get("message", response.text)
        except Exception:
            detail = response.text
        raise RuntimeError(f"GitHub API {response.status_code}: {detail}")
    if response.status_code == 204 or not response.content:
        return {}
    return response.json()


async def github_repo_info(raw):
    args = _github_args(raw)
    repository = _repo(args)
    data = await _github("GET", f"/repos/{repository}")
    if not data.get("available", True):
        return data["message"]
    fields = {key: data.get(key) for key in (
        "full_name", "html_url", "description", "default_branch",
        "private", "archived", "open_issues_count"
    )}
    return json.dumps(fields, ensure_ascii=False)


async def github_create_issue(raw):
    args = _github_args(raw)
    repository = _repo(args)
    title = str(args.get("title", "")).strip()
    body = str(args.get("body", "")).strip()
    if not title or not body:
        raise ValueError("GitHub issue requires non-empty title and body.")
    data = await _github("POST", f"/repos/{repository}/issues", {
        "title": title[:240], "body": body[:60000]
    })
    if not data.get("available", True):
        return data["message"]
    return json.dumps({
        "issue_number": data.get("number"),
        "url": data.get("html_url"),
        "title": data.get("title")
    }, ensure_ascii=False)


async def github_create_branch(raw):
    args = _github_args(raw)
    repository = _repo(args)
    branch = str(args.get("branch", "")).strip()
    if not branch or len(branch) > 240 or branch.startswith("/") or ".." in branch:
        raise ValueError("Provide a valid branch name.")
    repo_data = await _github("GET", f"/repos/{repository}")
    if not repo_data.get("available", True):
        return repo_data["message"]
    base = str(args.get("from_branch") or repo_data.get("default_branch") or "main")
    ref = await _github("GET", f"/repos/{repository}/git/ref/heads/{quote(base, safe='')}")
    created = await _github("POST", f"/repos/{repository}/git/refs", {
        "ref": f"refs/heads/{branch}", "sha": ref["object"]["sha"]
    })
    return json.dumps({
        "branch": branch, "ref": created.get("ref"),
        "sha": created.get("object", {}).get("sha")
    }, ensure_ascii=False)


async def github_write_file(raw):
    args = _github_args(raw)
    repository = _repo(args)
    path = str(args.get("path", "")).strip().lstrip("/")
    content = args.get("content")
    message = str(args.get("message", "Add agent-generated file")).strip()
    branch = str(args.get("branch", "")).strip()
    if not path or ".." in path.split("/") or not isinstance(content, str):
        raise ValueError("Provide a safe file path and text content.")
    if len(content.encode("utf-8")) > 700_000:
        raise ValueError("Text file exceeds the 700 KB tool limit.")
    endpoint = f"/repos/{repository}/contents/{quote(path, safe='/')}"
    params = {"ref": branch} if branch else None
    current = None
    try:
        current = await _github("GET", endpoint, params=params)
        if not current.get("available", True):
            return current["message"]
    except RuntimeError as exc:
        if "GitHub API 404" not in str(exc):
            raise
    payload = {
        "message": message[:240],
        "content": base64.b64encode(content.encode("utf-8")).decode("ascii"),
    }
    if branch:
        payload["branch"] = branch
    if current and current.get("sha"):
        payload["sha"] = current["sha"]
    result = await _github("PUT", endpoint, payload)
    if not result.get("available", True):
        return result["message"]
    return json.dumps({
        "path": path,
        "url": result.get("content", {}).get("html_url"),
        "commit_url": result.get("commit", {}).get("html_url"),
        "branch": branch or "repository default branch",
    }, ensure_ascii=False)


async def github_open_pull_request(raw):
    args = _github_args(raw)
    repository = _repo(args)
    title = str(args.get("title", "")).strip()
    head = str(args.get("head", "")).strip()
    base = str(args.get("base", "")).strip()
    body = str(args.get("body", "")).strip()
    if not title or not head or not base:
        raise ValueError("Pull request requires title, head branch, and base branch.")
    result = await _github("POST", f"/repos/{repository}/pulls", {
        "title": title[:240], "head": head, "base": base, "body": body[:60000]
    })
    if not result.get("available", True):
        return result["message"]
    return json.dumps({
        "number": result.get("number"),
        "url": result.get("html_url"),
        "state": result.get("state")
    }, ensure_ascii=False)


TOOLS = {
    "web_search": search_web,
    "fetch_public_page": fetch_page,
    "github_repo_info": github_repo_info,
    "github_create_issue": github_create_issue,
    "github_create_branch": github_create_branch,
    "github_write_file": github_write_file,
    "github_open_pull_request": github_open_pull_request,
}
