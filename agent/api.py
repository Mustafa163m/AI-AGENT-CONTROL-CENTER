import hmac
import json
import re
from pathlib import Path
from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from .config import settings
from .models import TaskRequest
from .store import Store
from .orchestrator import Orchestrator

store = Store(settings.database)
engine = Orchestrator(store)
app = FastAPI(title="Agent Control Center", version="0.2.0")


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
    if (settings.github_token or network_exposed) and not settings.auth:
        raise HTTPException(503, "Set a strong AGENT_API_KEY before network access or GitHub integration.")
    if settings.auth and not hmac.compare_digest(settings.auth, key or ""):
        raise HTTPException(401, "Invalid X-Agent-Key")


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
    await engine.submit(task["id"])
    return {"kind": "task", "reply": reply[:4000], "task": task}


@app.post("/api/tasks")
async def create(body: TaskRequest, x_agent_key: str | None = Header(default=None)):
    auth(x_agent_key)
    task = store.create(body.prompt, body.title or body.prompt[:80],
                        ["lead-orchestrator", "specialist-pools"], body.max_steps)
    await engine.submit(task["id"])
    return task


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
