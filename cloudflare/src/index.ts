import type { Env, TaskRow, StepRow, QueueBatch, TaskMessage } from "./types";
import { HttpError } from "./types";
import { dbRun, dbFirst, dbAll, isoNow, readBody, requireActor, registerAccount, loginAccount, logoutAccount } from "./security";
import { openRouter, extractJsonObject } from "./llm";
import { createTask, publicTask, processTaskMessage, failTaskAfterRetries, maxInflightTasks } from "./tasks";

const headers = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff"
};
function json(data: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), { status, headers: { ...headers, ...extraHeaders } });
}
function boundedInteger(value: unknown, fallback: number, minimum: number, maximum: number): number {
  const number = Number(value);
  if (!Number.isFinite(number)) return fallback;
  return Math.max(minimum, Math.min(maximum, Math.trunc(number)));
}
async function health(env: Env): Promise<Response> {
  let databaseOk = false;
  try {
    const requiredTables = ["users", "sessions", "auth_attempts", "tasks", "events", "task_steps"];
    const tables = await dbAll<{ name: string }>(
      env.DB, "SELECT name FROM sqlite_master WHERE type='table' AND name IN (?,?,?,?,?,?)", ...requiredTables);
    databaseOk = requiredTables.every(name => tables.some(table => table.name === name));
  } catch { databaseOk = false; }
  const provider = !!env.OPENROUTER_API_KEY;
  const queue = !!env.TASK_QUEUE;
  const adminKey = !!env.AGENT_API_KEY;
  const github = !!env.GITHUB_TOKEN && !!env.GITHUB_ALLOWED_REPOSITORIES?.split(",").some(item => item.trim());
  return json({
    ok: databaseOk && provider && queue && adminKey,
    database: databaseOk ? "D1" : "unavailable",
    orchestration: queue ? "Cloudflare Queues (GA)" : "unavailable",
    api_version: "4.0.0-cloudflare-ts",
    model: env.AGENT_MODEL || "openrouter/auto",
    pool_size: 5000,
    max_concurrency: boundedInteger(env.MAX_CONCURRENCY, 8, 1, 100),
    max_inflight_tasks: maxInflightTasks(env),
    authentication_required: true,
    configuration: { admin_key: adminKey, model_provider: provider, task_queue: queue },
    features: {
      chat: provider, task_orchestration: provider && queue,
      github, web_search: !!env.TAVILY_API_KEY, video_generation: false
    }
  });
}
async function chat(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const body = await readBody<{ message?: unknown; history?: unknown; max_steps?: unknown }>(request);
  if (typeof body.message !== "string" || !body.message.trim() || body.message.length > 12000) {
    throw new HttpError(422, "Message must contain between 1 and 12000 characters.");
  }
  const history = Array.isArray(body.history) ? body.history.slice(-12).flatMap(item => {
    if (!item || typeof item !== "object") return [];
    const turn = item as Record<string, unknown>;
    if (!["user", "assistant"].includes(String(turn.role)) || typeof turn.content !== "string") return [];
    return [{ role: String(turn.role), content: turn.content.slice(0, 6000) }];
  }) : [];
  let raw = "";
  try {
    raw = await openRouter(env, [
      { role: "system", content:
        "Reply in the user's language and use natural Iraqi Arabic when appropriate. Return ONLY JSON with keys intent, reply, title. intent is chat or task. Choose task only for multi-step work requiring execution; do not claim completion." },
      ...history,
      { role: "user", content: body.message }
    ]);
  } catch (error) {
    throw new HttpError(502, "AI provider request failed: " + (error instanceof Error ? error.message : String(error)).slice(0, 300));
  }
  const parsed = extractJsonObject(raw);
  const reply = typeof parsed.reply === "string" && parsed.reply.trim()
    ? parsed.reply.slice(0, 12000)
    : (Object.keys(parsed).length === 0 && raw.trim() ? raw.trim().slice(0, 12000) : "وصلتني رسالتك.");
  if (parsed.intent !== "task") return json({ kind: "chat", reply, task: null });
  const maxSteps = boundedInteger(body.max_steps, 8, 1, 20);
  const task = await createTask(env, body.message, String(parsed.title ?? body.message.slice(0, 80)), maxSteps);
  return json({ kind: "task", reply: reply.slice(0, 4000), task }, 202);
}
async function submitTask(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const body = await readBody<{ prompt?: unknown; title?: unknown; max_steps?: unknown }>(request);
  if (typeof body.prompt !== "string" || !body.prompt.trim() || body.prompt.length > 12000) {
    throw new HttpError(422, "Prompt must contain between 1 and 12000 characters.");
  }
  const maxSteps = boundedInteger(body.max_steps, 8, 1, 20);
  const task = await createTask(env, body.prompt, String(body.title ?? body.prompt.slice(0, 80)), maxSteps);
  return json(task, 202);
}
async function listTasks(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const url = new URL(request.url);
  const limit = boundedInteger(url.searchParams.get("limit"), 50, 1, 200);
  const tasks = await dbAll<TaskRow>(env.DB, "SELECT * FROM tasks ORDER BY created_at DESC LIMIT ?", limit);
  return json(tasks.map(publicTask));
}
async function taskRoute(request: Request, env: Env, taskId: string, action: string): Promise<Response> {
  await requireActor(request, env);
  if (!action && request.method === "GET") {
    const task = await dbFirst<TaskRow>(env.DB, "SELECT * FROM tasks WHERE id=?", taskId);
    if (!task) throw new HttpError(404, "Task not found.");
    const events = await dbAll(env.DB, "SELECT * FROM events WHERE task_id=? ORDER BY id", taskId);
    const steps = await dbAll<StepRow>(env.DB,
      "SELECT id,task_id,attempt,ordinal,agent_id,role,instruction,tool,tool_result,status,result,error,started_at,completed_at " +
      "FROM task_steps WHERE task_id=? ORDER BY attempt,ordinal", taskId);
    return json({ ...publicTask(task), events, steps });
  }
  if (action === "retry" && request.method === "POST") {
    const task = await dbFirst<TaskRow>(env.DB, "SELECT * FROM tasks WHERE id=?", taskId);
    if (!task) throw new HttpError(404, "Task not found.");
    if (!["failed", "cancelled"].includes(task.status)) {
      throw new HttpError(409, "Only failed or cancelled tasks can be retried.");
    }
    const nextAttempt = task.attempts + 1;
    const retryStamp = isoNow();
    const retryBatch = await env.DB.batch([
      env.DB.prepare(
        "UPDATE tasks SET status='queued',stage='plan',progress_index=0,plan_json=NULL,attempts=?," +
        "result=NULL,error=NULL,lease_token=NULL,lease_expires_at=NULL,updated_at=? " +
        "WHERE id=? AND attempts=? AND status IN ('failed','cancelled') " +
        "AND (SELECT COUNT(*) FROM tasks WHERE status IN ('queued','running') AND id<>?) < ?"
      ).bind(nextAttempt, retryStamp, taskId, task.attempts, taskId, maxInflightTasks(env)),
      env.DB.prepare(
        "INSERT INTO events(task_id,at,kind,detail) " +
        "SELECT ?,?,?,? WHERE EXISTS (SELECT 1 FROM tasks WHERE id=? AND attempts=? AND status='queued')"
      ).bind(taskId, retryStamp, "retry_requested", "A new task attempt was queued.", taskId, nextAttempt)
    ]);
    const changed = Number(retryBatch[0]?.meta?.changes ?? 0);
    if (!changed) {
      const count = await dbFirst<{ count: number }>(env.DB,
        "SELECT COUNT(*) AS count FROM tasks WHERE status IN ('queued','running')");
      if (Number(count?.count ?? 0) >= maxInflightTasks(env)) {
        throw new HttpError(429, "وصل الخادم إلى الحد الأقصى للمهام النشطة والمنتظرة. أعد المحاولة بعد توفر مساحة.", {
          "Retry-After": "10"
        });
      }
      throw new HttpError(409, "Task state changed; refresh and retry.");
    }
    try { await env.TASK_QUEUE.send({ task_id: taskId, attempt: nextAttempt }); }
    catch {
      await dbRun(env.DB, "UPDATE tasks SET status='failed',error=?,updated_at=? WHERE id=? AND attempts=?",
        "Queue publish failed.", isoNow(), taskId, nextAttempt);
      throw new HttpError(503, "Task queue is temporarily unavailable.");
    }
    const refreshed = await dbFirst<TaskRow>(env.DB, "SELECT * FROM tasks WHERE id=?", taskId);
    return json(publicTask(refreshed!), 202);
  }
  if (action === "cancel" && request.method === "POST") {
    const changed = await dbRun(env.DB,
      "UPDATE tasks SET status='cancelled',lease_token=NULL,lease_expires_at=NULL,updated_at=? " +
      "WHERE id=? AND status IN ('queued','running')", isoNow(), taskId);
    if (!changed) {
      const existing = await dbFirst<TaskRow>(env.DB, "SELECT * FROM tasks WHERE id=?", taskId);
      if (!existing) throw new HttpError(404, "Task not found.");
      if (existing.status === "completed" || existing.status === "failed") {
        throw new HttpError(409, "Task is already finished.");
      }
    } else {
      await dbRun(env.DB, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
        taskId, isoNow(), "cancelled", "Cancellation requested.");
    }
    return json({ cancelled: true });
  }
  throw new HttpError(404, "Not found.");
}
async function agents(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const url = new URL(request.url);
  const offset = boundedInteger(url.searchParams.get("offset"), 0, 0, 5000);
  const limit = boundedInteger(url.searchParams.get("limit"), 100, 1, 500);
  const roles = ["planner", "researcher", "analyst", "writer", "coder", "reviewer", "generalist"];
  const items = Array.from({ length: Math.max(0, Math.min(limit, 5000 - offset)) }, (_, index) => {
    const id = offset + index + 1;
    return {
      id: "agent-" + String(id).padStart(4, "0"),
      role: roles[(id - 1) % roles.length],
      state: "virtual/available"
    };
  });
  return json({ total: 5000, offset, agents: items });
}
async function runtime(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const counts = await dbAll<{ status: string; count: number }>(
    env.DB, "SELECT status,COUNT(*) AS count FROM tasks GROUP BY status");
  const byStatus = Object.fromEntries(counts.map(item => [item.status, Number(item.count)])) as Record<string, number>;
  const active = byStatus.running ?? 0;
  const queued = byStatus.queued ?? 0;
  const inflight = active + queued;
  const maximum = maxInflightTasks(env);
  return json({
    api_version: "4.0.0-cloudflare-ts",
    runtime: {
      worker_coroutines: active, max_concurrency: boundedInteger(env.MAX_CONCURRENCY, 8, 1, 100),
      active_tasks: active, queued_tasks: queued,
      inflight_tasks: inflight, max_inflight_tasks: maximum,
      available_task_slots: Math.max(0, maximum - inflight), saturated: inflight >= maximum,
      logical_agent_identities: 5000, worker_kind: "cloudflare-queues-ga"
    }
  });
}
async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url), path = url.pathname, method = request.method.toUpperCase();
  if (path === "/api/health" && method === "GET") return health(env);
  if (path === "/api/auth/register" && method === "POST") return registerAccount(request, env);
  if (path === "/api/auth/login" && method === "POST") return loginAccount(request, env);
  if (path === "/api/auth/me" && method === "GET") {
    const actor = await requireActor(request, env);
    return json({ id: actor.id, email: actor.email ?? "Server owner", role: actor.kind });
  }
  if (path === "/api/auth/logout" && method === "POST") return logoutAccount(request, env);
  if (path === "/api/chat" && method === "POST") return chat(request, env);
  if (path === "/api/tasks" && method === "POST") return submitTask(request, env);
  if (path === "/api/tasks" && method === "GET") return listTasks(request, env);
  const match = path.match(/^\/api\/tasks\/([^/]+)(?:\/(retry|cancel))?$/);
  if (match) {
    let taskId = "";
    try { taskId = decodeURIComponent(match[1]); }
    catch { throw new HttpError(400, "Invalid task identifier."); }
    return taskRoute(request, env, taskId, match[2] ?? "");
  }
  if (path === "/api/agents" && method === "GET") return agents(request, env);
  if (path === "/api/runtime" && method === "GET") return runtime(request, env);
  return json({ detail: "Not found." }, 404);
}

async function recoverStalledTasks(env: Env): Promise<void> {
  const cutoff = new Date(Date.now() - 2 * 60 * 1000).toISOString();
  const candidates = await dbAll<{ id: string; attempts: number; updated_at: string }>(
    env.DB,
    "SELECT id,attempts,updated_at FROM tasks WHERE status IN ('queued','running') AND " +
    "((lease_token IS NULL AND updated_at<?) OR (lease_expires_at IS NOT NULL AND lease_expires_at<? AND updated_at<?)) " +
    "ORDER BY updated_at ASC LIMIT 50",
    cutoff, cutoff, cutoff
  );
  for (const task of candidates) {
    try {
      await env.TASK_QUEUE.send({ task_id: task.id, attempt: task.attempts });
      await dbRun(env.DB,
        "UPDATE tasks SET updated_at=? WHERE id=? AND attempts=? AND updated_at=? AND status IN ('queued','running')",
        isoNow(), task.id, task.attempts, task.updated_at);
    } catch (error) {
      console.error("Stalled task recovery enqueue failed", task.id,
        error instanceof Error ? error.message : String(error));
    }
  }
}

async function handleQueue(batch: QueueBatch<TaskMessage>, env: Env): Promise<void> {
  for (const message of batch.messages) {
    if (batch.queue.endsWith("-dead-letter")) {
      console.error("Task reached the dead-letter queue", message.body?.task_id, message.attempts);
      message.ack();
      continue;
    }
    try {
      const retryAfter = await processTaskMessage(message.body, env);
      if (retryAfter !== null) message.retry({ delaySeconds: retryAfter });
      else message.ack();
    } catch (error) {
      console.error("Task queue processing failed", message.body?.task_id, message.attempts,
        error instanceof Error ? error.message : String(error));
      if (message.attempts >= 5 && message.body?.task_id) {
        await failTaskAfterRetries(env, message.body, error);
      }
      message.retry({ delaySeconds: Math.min(300, Math.max(5, 2 ** Math.min(message.attempts, 8))) });
    }
  }
}
export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try { return await route(request, env); }
    catch (error) {
      if (error instanceof HttpError) return json({ detail: error.message }, error.status, error.headers);
      console.error("API request failed", error instanceof Error ? error.message : String(error));
      return json({ detail: "Internal server error." }, 500);
    }
  },
  async queue(batch: QueueBatch<TaskMessage>, env: Env): Promise<void> {
    await handleQueue(batch, env);
  },
  async scheduled(_controller: { scheduledTime: number; cron: string }, env: Env, context: { waitUntil(promise: Promise<unknown>): void }): Promise<void> {
    context.waitUntil(recoverStalledTasks(env));
  }
};
