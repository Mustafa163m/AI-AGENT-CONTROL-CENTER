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
    allowed = settings.github_allowed_repositories
    if allowed and repository.lower() not in allowed:
        raise ValueError(
            f"Repository {repository} is outside GITHUB_ALLOWED_REPOSITORIES."
        )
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


async def github_dispatch_workflow(raw):
    args = _github_args(raw)
    repository = _repo(args)
    workflow = str(args.get("workflow") or args.get("workflow_id") or "").strip()
    ref = str(args.get("ref") or "main").strip()
    inputs = args.get("inputs") or {}
    if not workflow or "/" in workflow or ".." in workflow or not ref:
        raise ValueError("Provide a workflow filename (for example build.yml) or numeric workflow ID, and a branch ref.")
    if not isinstance(inputs, dict):
        raise ValueError("workflow inputs must be a JSON object.")
    result = await _github(
        "POST",
        f"/repos/{repository}/actions/workflows/{quote(workflow, safe='')}/dispatches",
        {"ref": ref, "inputs": inputs},
    )
    if not result.get("available", True):
        return result["message"]
    return json.dumps({
        "dispatched": True,
        "repository": repository,
        "workflow": workflow,
        "ref": ref,
        "message": "GitHub accepted the workflow dispatch. Query github_workflow_runs to track completion.",
        "runs_url": f"https://github.com/{repository}/actions",
    }, ensure_ascii=False)


async def github_workflow_runs(raw):
    args = _github_args(raw)
    repository = _repo(args)
    limit = max(1, min(20, int(args.get("limit", 10))))
    data = await _github("GET", f"/repos/{repository}/actions/runs", params={"per_page": limit})
    if not data.get("available", True):
        return data["message"]
    runs = []
    for item in data.get("workflow_runs", [])[:limit]:
        runs.append({
            "id": item.get("id"),
            "name": item.get("name"),
            "display_title": item.get("display_title"),
            "status": item.get("status"),
            "conclusion": item.get("conclusion"),
            "html_url": item.get("html_url"),
            "created_at": item.get("created_at"),
            "updated_at": item.get("updated_at"),
        })
    return json.dumps({"repository": repository, "runs": runs}, ensure_ascii=False)


async def github_workflow_artifacts(raw):
    args = _github_args(raw)
    repository = _repo(args)
    run_id = str(args.get("run_id", "")).strip()
    if not run_id.isdigit():
        raise ValueError("run_id must be the numeric GitHub Actions run ID.")
    data = await _github("GET", f"/repos/{repository}/actions/runs/{run_id}/artifacts")
    if not data.get("available", True):
        return data["message"]
    artifacts = []
    for item in data.get("artifacts", []):
        artifacts.append({
            "name": item.get("name"),
            "size_in_bytes": item.get("size_in_bytes"),
            "expired": item.get("expired"),
            "archive_download_url": item.get("archive_download_url"),
        })
    return json.dumps({
        "repository": repository,
        "run_id": int(run_id),
        "artifacts": artifacts,
    }, ensure_ascii=False)

async def github_list_releases(raw):
    args = _github_args(raw)
    repository = _repo(args)
    limit = max(1, min(10, int(args.get("limit", 5))))
    data = await _github("GET", f"/repos/{repository}/releases", params={"per_page": limit})
    if isinstance(data, dict) and not data.get("available", True):
        return data["message"]
    releases = []
    for release in data:
        releases.append({
            "tag": release.get("tag_name"),
            "name": release.get("name"),
            "url": release.get("html_url"),
            "assets": [{
                "name": asset.get("name"),
                "download_url": asset.get("browser_download_url"),
                "size": asset.get("size"),
            } for asset in release.get("assets", [])],
        })
    return json.dumps(releases, ensure_ascii=False)


async def github_list_workflow_runs(raw):
    args = _github_args(raw)
    repository = _repo(args)
    workflow = str(args.get("workflow", "")).strip()
    path = f"/repos/{repository}/actions/runs"
    if workflow:
        path = f"/repos/{repository}/actions/workflows/{quote(workflow, safe='/')}/runs"
    limit = max(1, min(20, int(args.get("limit", 10))))
    data = await _github("GET", path, params={"per_page": limit})
    if isinstance(data, dict) and not data.get("available", True):
        return data["message"]
    runs = data.get("workflow_runs", [])
    return json.dumps([{
        "id": run.get("id"),
        "name": run.get("name"),
        "status": run.get("status"),
        "conclusion": run.get("conclusion"),
        "branch": run.get("head_branch"),
        "commit": run.get("head_sha"),
        "url": run.get("html_url"),
    } for run in runs], ensure_ascii=False)


async def github_dispatch_workflow(raw):
    """Dispatch a GitHub Actions workflow, discover its run ID, and wait for its report."""
    import asyncio
    from datetime import datetime, timedelta, timezone

    args = _github_args(raw)
    repository = _repo(args)
    workflow = str(args.get("workflow", "")).strip()
    ref = str(args.get("ref", "")).strip()
    inputs = args.get("inputs", {})
    try:
        wait_seconds = max(0, min(900, int(args.get("wait_seconds", 300))))
        poll_seconds = max(5, min(30, int(args.get("poll_seconds", 10))))
    except (TypeError, ValueError):
        raise ValueError("wait_seconds and poll_seconds must be integers.")
    if not workflow or not ref or not isinstance(inputs, dict):
        raise ValueError("Workflow dispatch requires workflow, ref, and an inputs object.")
    if len(ref) > 255 or any(char.isspace() for char in ref):
        raise ValueError("Provide a valid branch or tag ref.")

    dispatched_at = datetime.now(timezone.utc)
    result = await _github(
        "POST",
        f"/repos/{repository}/actions/workflows/{quote(workflow, safe='')}/dispatches",
        {"ref": ref, "inputs": inputs},
    )
    if isinstance(result, dict) and not result.get("available", True):
        return result["message"]

    runs_path = f"/repos/{repository}/actions/workflows/{quote(workflow, safe='')}/runs"
    run_id = None
    run_url = None
    # GitHub's workflow_dispatch endpoint returns 204; poll the workflow runs
    # endpoint to discover the newly created run ID before waiting on it.
    for _ in range(12):
        data = await _github(
            "GET",
            runs_path,
            params={"event": "workflow_dispatch", "branch": ref, "per_page": 10},
        )
        if isinstance(data, dict) and not data.get("available", True):
            return data["message"]
        candidates = data.get("workflow_runs", []) if isinstance(data, dict) else []
        for item in candidates:
            created_at = item.get("created_at")
            try:
                created = datetime.fromisoformat(str(created_at).replace("Z", "+00:00"))
            except (TypeError, ValueError):
                continue
            if (
                item.get("event") == "workflow_dispatch"
                and item.get("head_branch") == ref
                and created >= dispatched_at - timedelta(seconds=15)
            ):
                run_id = item.get("id")
                run_url = item.get("html_url")
                break
        if run_id:
            break
        await asyncio.sleep(5)

    if not run_id:
        return json.dumps({
            "dispatched": True,
            "repository": repository,
            "workflow": workflow,
            "ref": ref,
            "status": "accepted_run_not_yet_visible",
            "message": "GitHub accepted the dispatch, but the run has not appeared in the API yet. Do not treat this as completed.",
            "actions_url": f"https://github.com/{repository}/actions",
        }, ensure_ascii=False)

    report = await github_wait_workflow_run(json.dumps({
        "repository": repository,
        "run_id": run_id,
        "wait_seconds": wait_seconds,
        "poll_seconds": poll_seconds,
    }))
    if isinstance(report, str):
        try:
            report_data = json.loads(report)
        except json.JSONDecodeError:
            report_data = {"wait_report": report}
    else:
        report_data = report
    if isinstance(report_data, dict):
        report_data["dispatched"] = True
        report_data["workflow"] = workflow
        report_data["ref"] = ref
        if run_url:
            report_data["run_url"] = run_url
        return json.dumps(report_data, ensure_ascii=False)
    return json.dumps({
        "dispatched": True,
        "run_id": run_id,
        "run_url": run_url,
        "wait_report": report_data,
    }, ensure_ascii=False)


async def github_get_workflow_run(raw):
    args = _github_args(raw)
    repository = _repo(args)
    try:
        run_id = int(args.get("run_id", 0))
    except (TypeError, ValueError):
        run_id = 0
    if run_id <= 0:
        raise ValueError("A positive GitHub Actions run_id is required.")
    data = await _github("GET", f"/repos/{repository}/actions/runs/{run_id}")
    if isinstance(data, dict) and not data.get("available", True):
        return data["message"]
    return json.dumps({
        "id": data.get("id"),
        "name": data.get("name"),
        "status": data.get("status"),
        "conclusion": data.get("conclusion"),
        "branch": data.get("head_branch"),
        "url": data.get("html_url"),
        "run_number": data.get("run_number"),
    }, ensure_ascii=False)


async def github_wait_workflow_run(raw):
    """Wait a bounded time for an Actions run, then return run and artifact links."""
    import asyncio

    args = _github_args(raw)
    repository = _repo(args)
    try:
        run_id = int(args.get("run_id", 0))
        wait_seconds = max(0, min(900, int(args.get("wait_seconds", 120))))
        poll_seconds = max(5, min(30, int(args.get("poll_seconds", 10))))
    except (TypeError, ValueError):
        raise ValueError("run_id, wait_seconds, and poll_seconds must be integers.")
    if run_id <= 0:
        raise ValueError("A positive GitHub Actions run_id is required.")

    loop = asyncio.get_running_loop()
    deadline = loop.time() + wait_seconds
    while True:
        run = await _github("GET", f"/repos/{repository}/actions/runs/{run_id}")
        if isinstance(run, dict) and not run.get("available", True):
            return run["message"]
        status = run.get("status")
        if status == "completed" or loop.time() >= deadline:
            artifacts = []
            if status == "completed":
                data = await _github(
                    "GET", f"/repos/{repository}/actions/runs/{run_id}/artifacts"
                )
                if isinstance(data, dict) and not data.get("available", True):
                    artifact_note = data["message"]
                else:
                    artifact_note = None
                    for item in data.get("artifacts", []):
                        artifacts.append({
                            "name": item.get("name"),
                            "size_in_bytes": item.get("size_in_bytes"),
                            "expired": item.get("expired"),
                            "download_page_url": f"https://github.com/{repository}/actions/runs/{run_id}/artifacts",
                        })
            else:
                artifact_note = "Run is still active; query this run again to collect the final artifacts."

            return json.dumps({
                "repository": repository,
                "run_id": run_id,
                "name": run.get("name"),
                "status": status,
                "conclusion": run.get("conclusion"),
                "run_url": run.get("html_url"),
                "artifacts": artifacts,
                "artifact_note": artifact_note,
            }, ensure_ascii=False)

        await asyncio.sleep(min(poll_seconds, max(1, deadline - loop.time())))



TOOLS = {
    "web_search": search_web,
    "fetch_public_page": fetch_page,
    "github_repo_info": github_repo_info,
    "github_create_issue": github_create_issue,
    "github_create_branch": github_create_branch,
    "github_write_file": github_write_file,
    "github_open_pull_request": github_open_pull_request,
    "github_list_releases": github_list_releases,
    "github_list_workflow_runs": github_list_workflow_runs,
    "github_dispatch_workflow": github_dispatch_workflow,
    "github_get_workflow_run": github_get_workflow_run,
    "github_workflow_artifacts": github_workflow_artifacts,
    "github_wait_workflow_run": github_wait_workflow_run,
}
