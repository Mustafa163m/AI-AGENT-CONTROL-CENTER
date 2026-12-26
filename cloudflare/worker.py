"""Cloudflare-native API for Agent Control Center v4.

Uses D1 for durable state and Cloudflare Queues for durable task delivery.
The existing Docker/FastAPI backend remains available for self-hosted installs.
"""
import hashlib
import hmac
import json
import re
import secrets
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import httpx2 as httpx
from fastapi import FastAPI, Header, HTTPException, Request
from pydantic import BaseModel, Field
from workers import WorkerEntrypoint, asgi

app = FastAPI(title="Agent Control Center", version="4.0.0-cloudflare")


def now():
    return datetime.now(timezone.utc).isoformat()


def db(request: Request):
    env = request.scope.get("env")
    if env is None or not getattr(env, "DB", None):
        raise HTTPException(503, "Cloudflare D1 binding DB is not configured.")
    return env.DB


def env(request: Request):
    value = request.scope.get("env")
    if value is None:
        raise HTTPException(503, "Worker environment is unavailable.")
    return value


async def run(database, sql, *values):
    statement = database.prepare(sql)
    if values:
        statement = statement.bind(*values)
    return await statement.run()


async def first(database, sql, *values):
    statement = database.prepare(sql)
    if values:
        statement = statement.bind(*values)
    return await statement.first()


async def rows(database, sql, *values):
    statement = database.prepare(sql)
    if values:
        statement = statement.bind(*values)
    result = await statement.all()
    return result.results or []


def normalized_email(value):
    email = value.strip().lower()
    if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        raise HTTPException(422, "Enter a valid email address.")
    return email


def password_hash(password, salt_hex):
    return hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt_hex), 310_000).hex()


async def actor(request: Request, key: str | None):
    settings = env(request)
    admin_key = getattr(settings, "AGENT_API_KEY", None)
    if admin_key and key and hmac.compare_digest(str(admin_key), key):
        return {"kind": "admin", "id": "admin"}
    if key:
        digest = hashlib.sha256(key.encode()).hexdigest()
        user = await first(db(request), """
            SELECT users.id, users.email FROM sessions
            JOIN users ON users.id=sessions.user_id
            WHERE sessions.token_hash=? AND sessions.expires_at>?
        """, digest, now())
        if user:
            return {"kind": "user", **user}
    if not admin_key:
        raise HTTPException(503, "Set AGENT_API_KEY as a Cloudflare Worker secret before using the API.")
    raise HTTPException(401, "Invalid or expired session.")


async def require_actor(request: Request, x_agent_key: str | None):
    return await actor(request, x_agent_key)


class RegisterBody(BaseModel):
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=10, max_length=128)


class LoginBody(BaseModel):
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=1, max_length=128)


class ChatTurn(BaseModel):
    role: str
    content: str = Field(min_length=1, max_length=6000)


class ChatBody(BaseModel):
    message: str = Field(min_length=1, max_length=12000)
    history: list[ChatTurn] = Field(default_factory=list)
    max_steps: int = Field(default=8, ge=1, le=20)


class TaskBody(BaseModel):
    prompt: str = Field(min_length=1, max_length=12000)
    title: str = Field(default="", max_length=160)
    max_steps: int = Field(default=8, ge=1, le=20)


async def create_session(database, user):
    token = secrets.token_urlsafe(36)
    expiry = (datetime.now(timezone.utc) + timedelta(days=30)).isoformat()
    await run(database,
        "INSERT INTO sessions(token_hash,user_id,created_at,expires_at) VALUES(?,?,?,?)",
        hashlib.sha256(token.encode()).hexdigest(), user["id"], now(), expiry)
    return {"access_token": token, "token_type": "bearer", "expires_at": expiry,
            "user": {"id": user["id"], "email": user["email"]}}


@app.get("/api/health")
async def health(request: Request):
    try:
        await first(db(request), "SELECT 1 AS ok")
        database_ok = True
    except Exception:
        database_ok = False
    settings = env(request)
    queue_ok = bool(getattr(settings, "TASK_QUEUE", None))
    auth_ok = bool(getattr(settings, "AGENT_API_KEY", None))
    provider_ok = bool(getattr(settings, "OPENROUTER_API_KEY", None))
    return {
        "ok": database_ok and queue_ok and auth_ok and provider_ok,
        "database": "D1" if database_ok else "unavailable",
        "queue": "Cloudflare Queues" if queue_ok else "unavailable",
        "configuration": {"admin_key": auth_ok, "model_provider": provider_ok},
        "api_version": "4.0.0-cloudflare",
        "features": {
            "chat": bool(getattr(settings, "OPENROUTER_API_KEY", None)),
            "task_orchestration": bool(getattr(settings, "OPENROUTER_API_KEY", None) and getattr(settings, "TASK_QUEUE", None)),
            "github": bool(getattr(settings, "GITHUB_TOKEN", None)),
            "web_search": bool(getattr(settings, "TAVILY_API_KEY", None)),
            "video_generation": False
        }
    }


@app.post("/api/auth/register")
async def register(body: RegisterBody, request: Request, x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    database = db(request)
    email = normalized_email(body.email)
    salt = secrets.token_bytes(16).hex()
    user = {"id": str(uuid4()), "email": email}
    inserted = await run(database, """
        INSERT INTO users(id,email,password_salt,password_hash,created_at)
        SELECT ?,?,?,?,?
        WHERE NOT EXISTS (SELECT 1 FROM users)
    """, user["id"], email, salt, password_hash(body.password, salt), now())
    if int(getattr(inserted.meta, "changes", 0)) != 1:
        raise HTTPException(409, "This server already has its owner account.")
    return {"created": True, "user": user}


@app.post("/api/auth/login")
async def login(body: LoginBody, request: Request):
    database = db(request)
    email = normalized_email(body.email)
    ip = request.headers.get("CF-Connecting-IP", "unknown")
    ip_hash = hashlib.sha256(ip.encode()).hexdigest()
    since = (datetime.now(timezone.utc) - timedelta(minutes=15)).isoformat()
    attempts = await first(database,
        "SELECT COUNT(*) AS count FROM auth_attempts WHERE ip_hash=? AND attempted_at>=?",
        ip_hash, since)
    if int(attempts["count"]) >= 8:
        raise HTTPException(429, "Too many sign-in attempts. Try again in 15 minutes.")
    user = await first(database, "SELECT * FROM users WHERE email=?", email)
    if not user or not hmac.compare_digest(password_hash(body.password, user["password_salt"]), user["password_hash"]):
        await run(database, "INSERT INTO auth_attempts(ip_hash,attempted_at) VALUES(?,?)", ip_hash, now())
        raise HTTPException(401, "Email or password is incorrect.")
    await run(database, "DELETE FROM auth_attempts WHERE ip_hash=?", ip_hash)
    await run(database, "DELETE FROM auth_attempts WHERE attempted_at<?",
              (datetime.now(timezone.utc) - timedelta(days=1)).isoformat())
    return await create_session(database, user)


@app.get("/api/auth/me")
async def me(request: Request, x_agent_key: str | None = Header(default=None)):
    current = await require_actor(request, x_agent_key)
    return {"id": current["id"], "email": current.get("email", "Server owner"),
            "role": current["kind"]}


@app.post("/api/auth/logout")
async def logout(request: Request, x_agent_key: str | None = Header(default=None)):
    current = await require_actor(request, x_agent_key)
    if current["kind"] == "user":
        await run(db(request), "DELETE FROM sessions WHERE token_hash=?",
                  hashlib.sha256(x_agent_key.encode()).hexdigest())
    return {"logged_out": True}


async def create_task(request, prompt, title, max_steps):
    settings = env(request)
    queue = getattr(settings, "TASK_QUEUE", None)
    if queue is None:
        raise HTTPException(503, "Cloudflare Queue TASK_QUEUE is not configured.")
    task_id = str(uuid4())
    stamp = now()
    database = db(request)
    await run(database, """
        INSERT INTO tasks(id,title,prompt,status,created_at,updated_at,max_steps)
        VALUES(?,?,?,'queued',?,?,?)
    """, task_id, title[:160], prompt, stamp, stamp, max_steps)
    await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
              task_id, stamp, "queued", "Task accepted and written to durable queue.")
    try:
        await queue.send({"task_id": task_id})
    except Exception as exc:
        await run(database, "UPDATE tasks SET status='failed',error=?,updated_at=? WHERE id=?",
                  "Queue publish failed: " + str(exc)[:500], now(), task_id)
        raise HTTPException(503, "Task queue is temporarily unavailable.")
    return await first(database, "SELECT * FROM tasks WHERE id=?", task_id)


async def model_call(settings, messages):
    key = getattr(settings, "OPENROUTER_API_KEY", None)
    if not key:
        raise RuntimeError("OPENROUTER_API_KEY is not configured as a Worker secret.")
    base = str(getattr(settings, "OPENROUTER_BASE_URL", "https://openrouter.ai/api/v1")).rstrip("/")
    model = str(getattr(settings, "AGENT_MODEL", "openrouter/auto"))
    async with httpx.AsyncClient(timeout=90) as client:
        response = await client.post(base + "/chat/completions",
            headers={"Authorization": "Bearer " + str(key), "Content-Type": "application/json",
                     "X-Title": "Agent Control Center"},
            json={"model": model, "messages": messages, "temperature": 0.2})
        response.raise_for_status()
        return response.json()["choices"][0]["message"]["content"] or ""


@app.post("/api/chat")
async def chat(body: ChatBody, request: Request, x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    settings = env(request)
    history = [{"role": t.role, "content": t.content[:6000]} for t in body.history[-12:]
               if t.role in {"user", "assistant"}]
    system = ("Reply in the user's language and use natural Iraqi Arabic when appropriate. "
              "Return ONLY JSON with keys intent, reply, title. intent is chat or task. "
              "Choose task only for multi-step work requiring execution; do not claim completion.")
    try:
        raw = await model_call(settings, [{"role":"system","content":system}, *history,
                                          {"role":"user","content":body.message}])
        match = re.search(r"\{[\s\S]*\}", raw)
        parsed = json.loads(match.group(0)) if match else {}
    except Exception as exc:
        raise HTTPException(502, "AI provider request failed: " + str(exc)[:300])
    reply = parsed.get("reply") if isinstance(parsed, dict) else None
    if not isinstance(reply, str) or not reply.strip():
        reply = "وصلتني رسالتك."
    if parsed.get("intent") != "task":
        return {"kind":"chat", "reply":reply[:12000], "task":None}
    task = await create_task(request, body.message,
        str(parsed.get("title") or body.message[:80]), body.max_steps)
    return {"kind":"task", "reply":reply[:4000], "task":task}


@app.post("/api/tasks")
async def submit_task(body: TaskBody, request: Request,
                      x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    task = await create_task(request, body.prompt, body.title or body.prompt[:80], body.max_steps)
    return task


@app.get("/api/tasks")
async def list_tasks(request: Request, limit: int = 50,
                     x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    return await rows(db(request),
        "SELECT * FROM tasks ORDER BY created_at DESC LIMIT ?", max(1, min(limit, 200)))


@app.get("/api/tasks/{task_id}")
async def get_task(task_id: str, request: Request,
                   x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    database = db(request)
    task = await first(database, "SELECT * FROM tasks WHERE id=?", task_id)
    if not task:
        raise HTTPException(404, "Task not found")
    task["events"] = await rows(database,
        "SELECT * FROM events WHERE task_id=? ORDER BY id", task_id)
    task["steps"] = await rows(database,
        "SELECT * FROM task_steps WHERE task_id=? ORDER BY ordinal", task_id)
    return task


@app.post("/api/tasks/{task_id}/retry")
async def retry_task(task_id: str, request: Request,
                     x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    database = db(request)
    task = await first(database, "SELECT * FROM tasks WHERE id=?", task_id)
    if not task:
        raise HTTPException(404, "Task not found")
    if task["status"] not in {"failed", "cancelled"}:
        raise HTTPException(409, "Only failed or cancelled tasks can be retried.")
    await run(database, "UPDATE tasks SET status='queued',result=NULL,error=NULL,updated_at=? WHERE id=?",
              now(), task_id)
    await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
              task_id, now(), "retry_requested", "Task retry queued.")
    queue = getattr(env(request), "TASK_QUEUE", None)
    if queue is None:
        await run(database, "UPDATE tasks SET status='failed',error=?,updated_at=? WHERE id=?",
                  "Queue binding is unavailable.", now(), task_id)
        raise HTTPException(503, "Task queue is not configured.")
    try:
        await queue.send({"task_id": task_id})
    except Exception as exc:
        await run(database, "UPDATE tasks SET status='failed',error=?,updated_at=? WHERE id=?",
                  "Queue publish failed: " + str(exc)[:500], now(), task_id)
        raise HTTPException(503, "Task queue is temporarily unavailable.")
    return await first(database, "SELECT * FROM tasks WHERE id=?", task_id)


@app.post("/api/tasks/{task_id}/cancel")
async def cancel_task(task_id: str, request: Request,
                      x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    database = db(request)
    task = await first(database, "SELECT id FROM tasks WHERE id=?", task_id)
    if not task:
        raise HTTPException(404, "Task not found")
    await run(database, "UPDATE tasks SET status='cancelled',updated_at=? WHERE id=?", now(), task_id)
    await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
              task_id, now(), "cancelled", "Cancellation requested.")
    return {"cancelled": True}


@app.get("/api/agents")
async def agents(request: Request, offset: int = 0, limit: int = 100,
                 x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    roles = ("planner","researcher","analyst","writer","coder","reviewer","generalist")
    total = 5000
    start, size = max(0, offset), max(0, min(500, limit))
    items = [{"id":f"agent-{i:04d}","role":roles[(i-1)%len(roles)],"state":"virtual/available"}
             for i in range(start+1, min(total, start+size)+1)]
    return {"total":total,"offset":start,"agents":items}


@app.get("/api/runtime")
async def runtime(request: Request, x_agent_key: str | None = Header(default=None)):
    await require_actor(request, x_agent_key)
    counts = await rows(db(request), "SELECT status,COUNT(*) AS count FROM tasks GROUP BY status")
    by_status = {str(item["status"]): int(item["count"]) for item in counts}
    settings = env(request)
    return {"api_version":"4.0.0-cloudflare", "runtime":{
        "worker_coroutines": 1,
        "max_concurrency": max(1, min(250, int(getattr(settings, "MAX_CONCURRENCY", 8)))),
        "active_tasks": by_status.get("running", 0),
        "queued_tasks": by_status.get("queued", 0),
        "logical_agent_identities": 5000,
        "worker_kind": "cloudflare-queues"
    }}


async def process_task(settings, database, task_id):
    task = await first(database, "SELECT * FROM tasks WHERE id=?", task_id)
    if not task or task["status"] in {"completed", "cancelled"}:
        return
    claim = await run(database,
        "UPDATE tasks SET status='running',error=NULL,updated_at=? WHERE id=? AND status IN ('queued','failed')",
        now(), task_id)
    if int(getattr(claim.meta, "changes", 0)) == 0:
        return
    await run(database,
        "UPDATE task_steps SET status='interrupted',completed_at=? WHERE task_id=? AND status='running'",
        now(), task_id)
    await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
              task_id, now(), "started", "Durable queue consumer claimed task.")
    try:
        plan_raw = await model_call(settings, [
            {"role":"system","content":'Plan the task into JSON only: {"steps":[{"role":"researcher|analyst|writer|coder|reviewer|generalist","instruction":"..."}]}. Keep within the requested step limit.'},
            {"role":"user","content":task["prompt"]}])
        match = re.search(r"\{[\s\S]*\}", plan_raw)
        plan = json.loads(match.group(0)).get("steps", []) if match else []
        if not isinstance(plan, list):
            plan = []
        plan = [x for x in plan if isinstance(x, dict)][:max(1, min(int(task["max_steps"]), 20))]
        if not plan:
            plan = [{"role":"generalist","instruction":"Complete the requested task directly."}]
        results = []
        previous = await first(database,
            "SELECT COALESCE(MAX(ordinal),0) AS last_ordinal FROM task_steps WHERE task_id=?", task_id)
        next_ordinal = int(previous["last_ordinal"]) + 1
        for index, step in enumerate(plan):
            ordinal = next_ordinal + index
            current = await first(database, "SELECT status FROM tasks WHERE id=?", task_id)
            if not current or current["status"] == "cancelled":
                return
            role = str(step.get("role","generalist"))
            if role not in {"planner","researcher","analyst","writer","coder","reviewer","generalist"}:
                role = "generalist"
            instruction = str(step.get("instruction",""))[:6000]
            step_id = str(uuid4())
            await run(database, """INSERT INTO task_steps
                (id,task_id,ordinal,agent_id,role,instruction,tool,status,started_at)
                VALUES(?,?,?,?,?,?,'none','running',?)""",
                step_id, task_id, ordinal, f"{role}-{ordinal:02d}", role, instruction, now())
            answer = await model_call(settings, [
                {"role":"system","content":f"You are specialist {role}. Complete only the assigned step. Be honest about limitations."},
                {"role":"user","content":f"Task: {task['prompt']}\nInstruction: {instruction}\nEarlier results: {json.dumps(results,ensure_ascii=False)[-6000:]}"}])
            results.append({"agent":f"{role}-{ordinal:02d}","role":role,"result":answer[:12000]})
            await run(database, """UPDATE task_steps SET status='completed',result=?,completed_at=?
                WHERE id=?""", answer[:12000], now(), step_id)
            await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
                task_id, now(), "step_completed", f"{role}-{ordinal:02d} finished.")
        final = await model_call(settings, [
            {"role":"system","content":"Synthesize the specialist work. Clearly disclose limitations; never claim external actions that were not performed."},
            {"role":"user","content":task["prompt"]+"\n"+json.dumps(results,ensure_ascii=False)}])
        await run(database, "UPDATE tasks SET status='completed',result=?,updated_at=? WHERE id=?",
                  final[:30000], now(), task_id)
        await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
                  task_id, now(), "completed", "Final response ready.")
    except Exception as exc:
        await run(database, "UPDATE tasks SET status='failed',error=?,updated_at=? WHERE id=?",
                  f"{type(exc).__name__}: {exc}"[:2000], now(), task_id)
        await run(database, "INSERT INTO events(task_id,at,kind,detail) VALUES(?,?,?,?)",
                  task_id, now(), "error", str(exc)[:2000])
        raise


class Default(WorkerEntrypoint):
    async def fetch(self, request):
        return await asgi.fetch(app, request, self.env)

    async def queue(self, batch):
        for message in batch.messages:
            try:
                body = message.body
                task_id = body.get("task_id") if isinstance(body, dict) else getattr(body, "task_id", None)
                if not task_id:
                    raise ValueError("Queue message is missing task_id.")
                await process_task(self.env, self.env.DB, str(task_id))
                message.ack()
            except Exception:
                message.retry()
