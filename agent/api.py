import hmac
from pathlib import Path
from fastapi import FastAPI,Header,HTTPException
from fastapi.responses import HTMLResponse
from .config import settings
from .models import TaskRequest
from .store import Store
from .orchestrator import Orchestrator
store=Store(settings.database); engine=Orchestrator(store)
app=FastAPI(title="Agent Control Center",version="0.1.0")
@app.on_event("startup")
async def boot():await engine.start()
def auth(key):
    if settings.auth and not hmac.compare_digest(settings.auth,key or ""):raise HTTPException(401,"Invalid X-Agent-Key")
@app.get("/api/health")
async def health():return {"ok":True,"pool_size":settings.pool_size,"max_concurrency":settings.concurrency,"model":settings.model}
@app.post("/api/tasks")
async def create(body:TaskRequest,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key); t=store.create(body.prompt,body.title or body.prompt[:80],["lead-orchestrator","specialist-pools"]); await engine.submit(t["id"]); return t
@app.get("/api/tasks")
async def tasks(limit:int=50,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key);return store.list(max(1,min(limit,200)))
@app.get("/api/tasks/{tid}")
async def task(tid:str,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key);t=store.get(tid)
    if not t:raise HTTPException(404,"Task not found")
    t["events"]=store.events(tid);return t
@app.post("/api/tasks/{tid}/cancel")
async def cancel(tid:str,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key)
    if not store.get(tid):raise HTTPException(404,"Task not found")
    await engine.cancel(tid);return {"cancelled":True}
@app.get("/api/agents")
async def agents(offset:int=0,limit:int=100,x_agent_key:str|None=Header(default=None)):
    auth(x_agent_key);a=engine.agents();return {"total":len(a),"agents":a[max(0,offset):max(0,offset)+min(500,limit)]}
@app.get("/",response_class=HTMLResponse)
async def dashboard():return (Path(__file__).parent.parent/"web"/"index.html").read_text()
