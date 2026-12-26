import hmac
import json
import re
import hashlib
import secrets
import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path
from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from .config import settings
from .models import TaskRequest
from .store import Store
from .orchestrator import Orchestrator, QueueSaturated

store = Store(settings.database)
engine = Orchestrator(store)
app = FastAPI(title="Agent Control Center", version="4.0.0-dev")


class AccountRegister(BaseModel):
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=10, max_length=128)


class AccountLogin(BaseModel):
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=1, max_length=128)


class ChatTurn(BaseModel):
    role: str
    content: str = Field(min_length=1, max_length=6000)


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=12000)
    history: list[ChatTurn] = Field(default_factory=list)
    max_steps: int = Field(default=8, ge=1, le=20)


@app.on_event("startup")
async def boot():
    await engine.start()


def auth(key):
    network_exposed = settings.host not in {"127.0.0.1", "localhost", "::1"}
    if settings.auth and hmac.compare_digest(settings.auth, key or ""):
        return {"kind": "admin", "id": "admin"}
    if key:
        token_hash = hashlib.sha256(key.encode("utf-8")).hexdigest()
        account = store.session_user(token_hash)
        if account:
            return {"kind": "user", **account}
    if (settings.github_token or network_exposed) and not settings.auth:
        raise HTTPException(503, "Set a strong AGENT_API_KEY before network access or GitHub integration.")
    if settings.auth:
        raise HTTPException(401, "Invalid or expired X-Agent-Key")
    return None


def _password_digest(password, salt):
    return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, 310_000).hex()


def _normal_email(value):
    email = value.strip().lower()
    if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        raise HTTPException(422, "Enter a valid email address.")
    return email


def _issue_session(user):
    token = secrets.token_urlsafe(36)
    expires = (datetime.now(timezone.utc) + timedelta(days=30)).isoformat()
    store.create_session(hashlib.sha256(token.encode("utf-8")).hexdigest(), user["id"], expires)
    return {"access_token": token, "token_type": "bearer", "expires_at": expires,
            "user": {"id": user["id"], "email": user["email"]}}


@app.post("/api/auth/register")
async def register_account(body: AccountRegister, x_agent_key: str | None = Header(default=None)):
    actor = auth(x_agent_key)
    if actor and actor.get("kind") != "admin":
        raise HTTPException(403, "Only the server owner can create accounts.")
    email = _normal_email(body.email)
    if store.user_count() > 0:
        raise HTTPException(409, "This server already has its personal owner account.")
    salt = secrets.token_bytes(16)
    password_hash = _password_digest(body.password, salt)
    try:
        user = store.create_user(email, salt.hex(), password_hash)
    except sqlite3.IntegrityError:
        raise HTTPException(409, "An account with this email already exists.")
    return {"created": True, "user": user}


@app.post("/api/auth/login")
async def login_account(body: AccountLogin, request: Request):
    email = _normal_email(body.email)
    client_ip = request.client.host if request.client else "unknown"
    since = (datetime.now(timezone.utc) - timedelta(minutes=15)).isoformat()
    if store.auth_attempt_count(client_ip, since) >= 8:
        raise HTTPException(429, "Too many sign-in attempts. Try again in 15 minutes.")
    user = store.user_by_email(email)
    if not user:
        store.record_auth_attempt(client_ip)
        _password_digest(body.password, b"\\x00" * 16)
        raise HTTPException(401, "Email or password is incorrect.")
    try:
        salt = bytes.fromhex(user["password_salt"])
    except ValueError:
        raise HTTPException(500, "Stored account credentials are invalid.")
    candidate = _password_digest(body.password, salt)
    if not hmac.compare_digest(candidate, user["password_hash"]):
        store.record_auth_attempt(client_ip)
        raise HTTPException(401, "Email or password is incorrect.")
    store.clear_auth_attempts(client_ip)
    return _issue_session(user)


@app.get("/api/auth/me")
async def current_account(x_agent_key: str | None = Header(default=None)):
    actor = auth(x_agent_key)
    if not actor:
        raise HTTPException(401, "Sign in to continue.")
    if actor["kind"] == "admin":
        return {"id": "admin", "email": "Server owner", "role": "admin"}
    return {"id": actor["id"], "email": actor["email"], "role": "user"}


@app.post("/api/auth/logout")
async def logout_account(x_agent_key: str | None = Header(default=None)):
    actor = auth(x_agent_key)
    if not actor:
        raise HTTPException(401, "No active session.")
    if actor["kind"] == "user":
        store.revoke_session(hashlib.sha256(x_agent_key.encode("utf-8")).hexdigest())
    return {"logged_out": True}


@app.get("/api/runtime")
async def runtime_status(x_agent_key: str | None = Header(default=None)):
    """Expose authenticated live scheduler metrics for the control-room dashboard."""
    auth(x_agent_key)
    return {
        "api_version": "4.0.0-dev",
        "runtime": engine.runtime_snapshot(),
    }


@app.get("/api/health")
async def health():
    return {
        "ok": True,
        "pool_size": settings.pool_size,
        "max_concurrency": settings.concurrency,
        "model": settings.model,
        "authentication_required": bool(
            settings.auth or settings.github_token or settings.host not in {"127.0.0.1", "localhost", "::1"}
        ),
        "features": {
            "chat": bool(settings.api_key),
            "task_orchestration": bool(settings.api_key),
            "web_search": bool(settings.web_enabled and settings.tavily_key),
            "github": bool(settings.github_token),
            "video_generation": False,
        },
    }


@app.post("/api/chat")
async def chat(body: ChatRequest, x_agent_key: str | None = Header(default=None)):
    """Answer ordinary chat or enqueue multi-step work."""
    auth(x_agent_key)
    if not settings.api_key:
        raise HTTPException(503, "OPENROUTER_API_KEY is not configured on the backend.")
    history = [
        {"role": turn.role, "content": turn.content[:6000]}
        for turn in body.history[-12:]
        if turn.role in {"user", "assistant"} and turn.content.strip()
    ]
    system = (
        "You are the conversational front door for a real task orchestration agent. "
        "Reply in the user's language; when the user writes Iraqi Arabic, use natural Iraqi Arabic. "
        "Return ONLY one JSON object with keys intent, reply, title. intent must be chat or task. "
        "Use chat for greetings, ordinary conversation, short factual explanations, and questions answerable directly. "
        "Use task for multi-step work, research requiring execution, creating deliverables, or actions on connected platforms. "
        "For chat, put the complete helpful answer in reply. For task, give a concise honest acknowledgement that it will be queued; "
        "do not claim completion. Set title to a short task title. Never claim an integration is connected or an asset was generated "
        "unless actual tool results later prove it."
    )
    raw = await engine.llm.ask(
        [{"role": "system", "content": system}, *history, {"role": "user", "content": body.message}]
    )
    parsed = None
    match = re.search(r"\{[\s\S]*\}", raw)
    if match:
        try:
            parsed = json.loads(match.group(0))
        except json.JSONDecodeError:
            pass
    intent = parsed.get("intent") if isinstance(parsed, dict) else "chat"
    reply = parsed.get("reply") if isinstance(parsed, dict) else raw
    if not isinstance(reply, str) or not reply.strip():
        reply = "وصلتني رسالتك. شنو تحب نسوي؟"
    if intent != "task":
        return {"kind": "chat", "reply": reply[:12000], "task": None}
    title = parsed.get("title") if isinstance(parsed, dict) else None
    if not isinstance(title, str) or not title.strip():
        title = body.message[:80]
    task = store.create(
        body.message, title[:160],
        ["lead-orchestrator", "specialist-pools"], body.max_steps
    )
    try:
        await engine.submit(task["id"])
    except QueueSaturated:
        store.update(task["id"], status="rejected", error="Server capacity reached; retry when a worker becomes available.")
        raise HTTPException(429, "الخادم مشغول حالياً ووصل إلى سعته المحددة. أعد المحاولة بعد قليل.", headers={"Retry-After": "10"})
    return {"kind": "task", "reply": reply[:4000], "task": task}


@app.post("/api/tasks")
async def create(body: TaskRequest, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    task = store.create(body.prompt, body.title or body.prompt[:80],
                        ["lead-orchestrator", "specialist-pools"], body.max_steps)
    try:
        await engine.submit(task["id"])
    except QueueSaturated:
        store.update(task["id"], status="rejected", error="Server capacity reached; retry when a worker becomes available.")
        raise HTTPException(429, "الخادم مشغول حالياً ووصل إلى سعته المحددة. أعد المحاولة بعد قليل.", headers={"Retry-After": "10"})
    return task


@app.post("/api/tasks/{tid}/retry")
async def retry_task(tid: str, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    item = store.get(tid)
    if not item:
        raise HTTPException(404, "Task not found")
    if item["status"] not in {"failed", "cancelled"}:
        raise HTTPException(409, "Only failed or cancelled tasks can be retried.")
    store.update(tid, status="queued", result=None, error=None)
    store.event(tid, "retry_requested", "Task retry queued by the user.")
    try:
        await engine.submit(tid)
    except QueueSaturated:
        store.update(tid, status=item["status"], error=item.get("error"))
        raise HTTPException(429, "الخادم مشغول حالياً ووصل إلى سعته المحددة. أعد المحاولة بعد قليل.", headers={"Retry-After": "10"})
    return store.get(tid)


@app.get("/api/tasks")
async def tasks(limit: int = 50, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    return store.list(max(1, min(limit, 200)))


@app.get("/api/tasks/{tid}")
async def task(tid: str, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    item = store.get(tid)
    if not item:
        raise HTTPException(404, "Task not found")
    item["events"] = store.events(tid)
    item["steps"] = store.steps(tid)
    return item


@app.post("/api/tasks/{tid}/cancel")
async def cancel(tid: str, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    if not store.get(tid):
        raise HTTPException(404, "Task not found")
    await engine.cancel(tid)
    return {"cancelled": True}


@app.get("/api/agents")
async def agents(offset: int = 0, limit: int = 100, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    all_agents = engine.agents()
    start = max(0, offset)
    size = max(0, min(500, limit))
    return {"total": len(all_agents), "offset": start, "agents": all_agents[start:start + size]}


@app.get("/", response_class=HTMLResponse)
async def dashboard():
    return (Path(__file__).parent.parent / "web" / "index.html").read_text(encoding="utf-8")
