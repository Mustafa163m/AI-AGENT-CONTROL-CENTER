import type { Env } from "./types";

function errorText(error: unknown): string { return error instanceof Error ? error.message : String(error); }
function isPrivateHost(hostname: string): boolean {
  const rawHost = hostname.toLowerCase();
  if (rawHost.includes(":")) return true; // Block IPv6, including mapped and link-local forms.
  const host = rawHost.endsWith(".") ? rawHost.slice(0, -1) : rawHost;
  if (host === "localhost" || host === "home.arpa" ||
      host.endsWith(".localhost") || host.endsWith(".local") ||
      host.endsWith(".internal") || host.endsWith(".lan") || host.endsWith(".home") ||
      host.endsWith(".corp") || host.endsWith(".intranet") || host.endsWith(".test") ||
      host.endsWith(".example") || host.endsWith(".invalid")) return true;
  const octets = host.split(".");
  if (octets.length !== 4 || !octets.every(part => part.length > 0 && Number.isInteger(Number(part)) && Number(part) >= 0 && Number(part) <= 255)) return false;
  const [a, b, c] = octets.map(Number);
  return a === 0 || a === 10 || a === 127 || a >= 224 ||
    (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && (b === 168 || (b === 0 && c === 0) || (b === 0 && c === 2) || (b === 88 && c === 99))) ||
    (a === 198 && (b === 18 || b === 19 || (b === 51 && c === 100))) ||
    (a === 203 && b === 0 && c === 113) || (a === 100 && b >= 64 && b <= 127);
}
export async function readLimitedText(response: Response, maxBytes: number): Promise<string> {
  const declaredLength = Number(response.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    await response.body?.cancel();
    throw new Error("Response exceeds the allowed size limit.");
  }
  if (!response.body) return "";
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let total = 0;
  let output = "";
  try {
    while (true) {
      const chunk = await reader.read();
      if (chunk.done) break;
      total += chunk.value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new Error("Response exceeds the allowed size limit.");
      }
      output += decoder.decode(chunk.value, { stream: true });
    }
    output += decoder.decode();
    return output;
  } finally {
    reader.releaseLock();
  }
}
export function safePublicUrl(value: unknown): string {
  const url = new URL(String(value ?? ""));
  if (!["http:", "https:"].includes(url.protocol) || !url.hostname || isPrivateHost(url.hostname)) {
    throw new Error("Only public HTTP(S) URLs are allowed.");
  }
  if (url.username || url.password) throw new Error("URLs containing credentials are blocked.");
  return url.toString();
}
export function repositoryName(env: Env, args: Record<string, unknown>): string {
  const repository = String(args.repository ?? "").trim();
  if (!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repository) || /(^|\/)\.{1,2}(?=\/|$)/.test(repository)) throw new Error("repository must use owner/name format.");
  const allowed = (env.GITHUB_ALLOWED_REPOSITORIES ?? "").split(",").map(item => item.trim().toLowerCase()).filter(Boolean);
  if (!allowed.length || !allowed.includes(repository.toLowerCase())) {
    throw new Error("Repository is not in the configured GitHub allowlist.");
  }
  if (!env.GITHUB_TOKEN) throw new Error("GitHub integration is not configured on this Worker.");
  return repository;
}
async function githubRequest(env: Env, method: string, path: string, payload?: unknown, params?: Record<string, string>): Promise<any> {
  if (!env.GITHUB_TOKEN) throw new Error("GitHub integration is not configured on this Worker.");
  const base = (env.GITHUB_API_URL || "https://api.github.com").replace(/\/+$/, "");
  const url = new URL(base + path);
  if (params) for (const [key, value] of Object.entries(params)) url.searchParams.set(key, value);
  const response = await fetch(url, {
    method, redirect: "manual",
    headers: {
      authorization: "Bearer " + env.GITHUB_TOKEN,
      accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28",
      ...(payload === undefined ? {} : { "content-type": "application/json" })
    },
    body: payload === undefined ? undefined : JSON.stringify(payload),
    signal: AbortSignal.timeout(35_000)
  });
  if (response.status === 204 || response.status === 304) return {};
  const text = await response.text();
  let data: any = {};
  try { data = text ? JSON.parse(text) : {}; } catch { data = { message: text }; }
  if (!response.ok) throw new Error("GitHub API " + response.status + ": " + String(data.message ?? text).slice(0, 500));
  return data;
}
function decodeBase64Utf8(value: string): string {
  const binary = atob(value.replace(/\s/g, ""));
  const bytes = Uint8Array.from(binary, character => character.charCodeAt(0));
  return new TextDecoder().decode(bytes);
}
const toolNames = [
  "none", "web_search", "fetch_public_page", "github_repo_info", "github_create_issue",
  "github_create_branch", "github_write_file", "github_open_pull_request",
  "github_list_releases", "github_list_workflow_runs", "github_dispatch_workflow",
  "github_get_workflow_run", "github_workflow_artifacts"
] as const;
export function normalizePlan(raw: string, maxSteps: number): Array<{
  role: string; instruction: string; tool: string; tool_input: Record<string, unknown>;
}> {
  const start = raw.indexOf("{"), end = raw.lastIndexOf("}");
  let parsed: Record<string, unknown> = {};
  if (start >= 0 && end > start) {
    try {
      const value = JSON.parse(raw.slice(start, end + 1));
      if (value && typeof value === "object" && !Array.isArray(value)) parsed = value as Record<string, unknown>;
    } catch { /* invalid model output falls back to one generalist step */ }
  }
  const source = Array.isArray(parsed.steps) ? parsed.steps : [];
  const validRoles = new Set(["planner", "researcher", "analyst", "writer", "coder", "reviewer", "generalist"]);
  const output: Array<{ role: string; instruction: string; tool: string; tool_input: Record<string, unknown> }> = [];
  for (const item of source) {
    if (!item || typeof item !== "object" || output.length >= maxSteps) continue;
    const value = item as Record<string, unknown>;
    const role = typeof value.role === "string" && validRoles.has(value.role) ? value.role : "generalist";
    const tool = typeof value.tool === "string" && (toolNames as readonly string[]).includes(value.tool) ? value.tool : "none";
    const toolInput = value.tool_input && typeof value.tool_input === "object" && !Array.isArray(value.tool_input)
      ? value.tool_input as Record<string, unknown> : {};
    output.push({ role, instruction: String(value.instruction ?? "Complete the assigned part of the task.").slice(0, 6000), tool, tool_input: toolInput });
  }
  return output.length ? output : [{ role: "generalist", instruction: "Complete the requested task directly.", tool: "none", tool_input: {} }];
}
export async function runTool(env: Env, tool: string, args: Record<string, unknown>, idempotencyKey: string): Promise<string> {
  if (tool === "web_search") {
    if (!env.TAVILY_API_KEY) throw new Error("Web search is not configured on this Worker.");
    const query = String(args.query ?? "").trim();
    if (!query) throw new Error("Search query is required.");
    const response = await fetch("https://api.tavily.com/search", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ api_key: env.TAVILY_API_KEY, query: query.slice(0, 1000), max_results: 6 }),
      signal: AbortSignal.timeout(25_000)
    });
    if (!response.ok) throw new Error("Web search provider returned HTTP " + response.status);
    const raw = await readLimitedText(response, 40_000);
    const data = JSON.parse(raw) as { results?: unknown[] };
    return JSON.stringify(data.results ?? []).slice(0, 12000);
  }
  if (tool === "fetch_public_page") {
    const url = safePublicUrl(args.url);
    const response = await fetch(url, {
      redirect: "manual", headers: { "user-agent": "AgentControlCenter/4.0" },
      signal: AbortSignal.timeout(20_000)
    });
    if (response.status >= 300 && response.status < 400) throw new Error("Redirects are not followed by the public-page tool.");
    if (!response.ok) throw new Error("Public page returned HTTP " + response.status);
    const type = response.headers.get("content-type") ?? "";
    if (!type.includes("text/") && !type.includes("json")) throw new Error("Only public text and JSON pages can be retrieved.");
    return await readLimitedText(response, 12_000);
  }
  const repository = repositoryName(env, args);
  const [owner, repo] = repository.split("/");
  const root = "/repos/" + encodeURIComponent(owner) + "/" + encodeURIComponent(repo);
  if (tool === "github_repo_info") {
    const data = await githubRequest(env, "GET", root);
    return JSON.stringify({
      full_name: data.full_name, html_url: data.html_url, description: data.description,
      default_branch: data.default_branch, private: data.private, archived: data.archived,
      open_issues_count: data.open_issues_count
    });
  }
  if (tool === "github_create_issue") {
    const title = String(args.title ?? "").trim(), body = String(args.body ?? "").trim();
    if (!title || !body) throw new Error("GitHub issue requires title and body.");
    const marker = "Agent Control Center Operation ID: " + idempotencyKey;
    const existing = await githubRequest(env, "GET", "/search/issues", undefined, {
      q: "repo:" + repository + " is:issue \"" + marker + "\"", per_page: "5"
    });
    const found = (existing.items ?? []).find((item: any) => String(item.body ?? "").includes(marker));
    if (found) return JSON.stringify({ issue_number: found.number, url: found.html_url, title: found.title, idempotent_replay: true });
    const created = await githubRequest(env, "POST", root + "/issues", {
      title: title.slice(0, 240), body: body.slice(0, 58000) + "\n\n" + marker
    });
    return JSON.stringify({ issue_number: created.number, url: created.html_url, title: created.title });
  }
  if (tool === "github_create_branch") {
    const branch = String(args.branch ?? "").trim();
    if (!branch || branch.length > 240 || branch.startsWith("/") || branch.includes("..")) throw new Error("Invalid branch name.");
    const existing = await githubRequest(env, "GET", root + "/git/ref/heads/" + encodeURIComponent(branch)).catch(() => null);
    if (existing) return JSON.stringify({ branch, sha: existing.object?.sha, already_exists: true });
    const info = await githubRequest(env, "GET", root);
    const base = String(args.from_branch ?? info.default_branch ?? "main");
    const ref = await githubRequest(env, "GET", root + "/git/ref/heads/" + encodeURIComponent(base));
    const result = await githubRequest(env, "POST", root + "/git/refs", { ref: "refs/heads/" + branch, sha: ref.object.sha });
    return JSON.stringify({ branch, ref: result.ref, sha: result.object?.sha });
  }
  if (tool === "github_write_file") {
    const path = String(args.path ?? "").replace(/^\/+/, "");
    const fileContent = args.content;
    const branch = String(args.branch ?? "").trim();
    if (!path || path.split("/").includes("..") || typeof fileContent !== "string") throw new Error("Safe path and text content are required.");
    if (new TextEncoder().encode(fileContent).length > 700_000) throw new Error("File exceeds 700 KB.");
    const endpoint = root + "/contents/" + path.split("/").map(encodeURIComponent).join("/");
    let current: any = null;
    try { current = await githubRequest(env, "GET", endpoint, undefined, branch ? { ref: branch } : undefined); }
    catch (error) { if (!String(error).includes("GitHub API 404")) throw error; }
    if (current?.content && decodeBase64Utf8(current.content) === fileContent) {
      return JSON.stringify({ path, url: current.html_url, unchanged: true });
    }
    const bytes = new TextEncoder().encode(fileContent);
    let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    const payload: Record<string, unknown> = {
      message: String(args.message ?? "Add agent-generated file").slice(0, 240),
      content: btoa(binary)
    };
    if (branch) payload.branch = branch;
    if (current?.sha) payload.sha = current.sha;
    const result = await githubRequest(env, "PUT", endpoint, payload);
    return JSON.stringify({ path, url: result.content?.html_url, commit_url: result.commit?.html_url });
  }
  if (tool === "github_open_pull_request") {
    const title = String(args.title ?? "").trim(), head = String(args.head ?? "").trim(), base = String(args.base ?? "").trim();
    if (!title || !head || !base) throw new Error("Pull request requires title, head, and base.");
    const existing = await githubRequest(env, "GET", root + "/pulls", undefined, {
      state: "open", head: owner + ":" + head, base, per_page: "20"
    });
    if (existing.length) return JSON.stringify({ number: existing[0].number, url: existing[0].html_url, state: "open", idempotent_replay: true });
    const result = await githubRequest(env, "POST", root + "/pulls", {
      title: title.slice(0, 240), head, base, body: String(args.body ?? "").slice(0, 60000)
    });
    return JSON.stringify({ number: result.number, url: result.html_url, state: result.state });
  }
  if (tool === "github_list_releases") {
    const limit = Math.max(1, Math.min(10, Number(args.limit ?? 5)));
    const data = await githubRequest(env, "GET", root + "/releases", undefined, { per_page: String(limit) });
    return JSON.stringify((data as any[]).map(item => ({
      tag: item.tag_name, name: item.name, url: item.html_url,
      assets: (item.assets ?? []).map((asset: any) => ({ name: asset.name, download_url: asset.browser_download_url, size: asset.size }))
    })));
  }
  if (tool === "github_list_workflow_runs") {
    const workflow = String(args.workflow ?? "").trim();
    const limit = Math.max(1, Math.min(20, Number(args.limit ?? 10)));
    const endpoint = workflow ? root + "/actions/workflows/" + encodeURIComponent(workflow) + "/runs" : root + "/actions/runs";
    const data = await githubRequest(env, "GET", endpoint, undefined, { per_page: String(limit) });
    return JSON.stringify((data.workflow_runs ?? []).map((run: any) => ({
      id: run.id, name: run.name, status: run.status, conclusion: run.conclusion,
      branch: run.head_branch, commit: run.head_sha, url: run.html_url
    })));
  }
  if (tool === "github_dispatch_workflow") {
    const workflow = String(args.workflow ?? "").trim(), ref = String(args.ref ?? "").trim();
    const inputs = args.inputs && typeof args.inputs === "object" ? args.inputs : {};
    if (!workflow || !ref) throw new Error("Workflow and ref are required.");
    await githubRequest(env, "POST", root + "/actions/workflows/" + encodeURIComponent(workflow) + "/dispatches", { ref, inputs });
    return JSON.stringify({ dispatched: true, workflow, ref, note: "Dispatch accepted; inspect workflow runs for its result." });
  }
  if (tool === "github_get_workflow_run") {
    const runId = String(args.run_id ?? "");
    if (!/^\d+$/.test(runId)) throw new Error("run_id must be numeric.");
    const data = await githubRequest(env, "GET", root + "/actions/runs/" + runId);
    return JSON.stringify({ id: data.id, name: data.name, status: data.status, conclusion: data.conclusion, url: data.html_url });
  }
  if (tool === "github_workflow_artifacts") {
    const runId = String(args.run_id ?? "");
    if (!/^\d+$/.test(runId)) throw new Error("run_id must be numeric.");
    const data = await githubRequest(env, "GET", root + "/actions/runs/" + runId + "/artifacts");
    return JSON.stringify((data.artifacts ?? []).map((item: any) => ({
      name: item.name, size_in_bytes: item.size_in_bytes, expired: item.expired, download_url: item.archive_download_url
    })));
  }
  throw new Error("Unsupported agent tool: " + tool);
}
