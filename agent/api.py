import hmac
from pathlib import Path
from fastapi import FastAPI,Header,HTTPException
from fastapi.responses import HTMLResponse
from .config import settings
from .models import TaskRequest
from .store import Store
from .orchestrator import Orchestrator

store=Store(settings.database)
engine=Orchestrator(store)
app=FastAPI(title="Agent Control Center",version="0.1.1")

@app.on_event("startup")
async def boot():await engine.start()

def auth(key):
    if settings.auth and not hmac.compare_digest(settings.auth,key or ""):
        raise HTTPException(401,"Invalid X-Agent-Key")

@app.get("/api/health")
async def health():
    return {"ok":True,"pool_size":settings.pool_size,"max_concurrency":settings.concurrency,"model":settings.model}

@app.post("/api/tasks")
async def create(body:TaskRequest,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    task=store.create(body.prompt,body.title or body.prompt[:80],
                      ["lead-orchestrator","specialist-pools"],body.max_steps)
    await engine.submit(task["id"])
    return task

@app.get("/api/tasks")
async def tasks(limit:int=50,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    return store.list(max(1,min(limit,200)))

@app.get("/api/tasks/{tid}")
async def task(tid:str,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    item=store.get(tid)
    if not item:raise HTTPException(404,"Task not found")
    item["events"]=store.events(tid)
    return item

@app.post("/api/tasks/{tid}/cancel")
async def cancel(tid:str,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    if not store.get(tid):raise HTTPException(404,"Task not found")
    await engine.cancel(tid)
    return {"cancelled":True}

@app.get("/api/agents")
async def agents(offset:int=0,limit:int=100,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    all_agents=engine.agents()
    start=max(0,offset);size=max(0,min(500,limit))
    return {"total":len(all_agents),"offset":start,"agents":all_agents[start:start+size]}

@app.get("/",response_class=HTMLResponse)
async def dashboard():
    return (Path(__file__).parent.parent/"web"/"index.html").read_text(encoding="utf-8")
