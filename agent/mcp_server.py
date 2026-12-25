import json
from mcp.server.fastmcp import FastMCP
from .config import settings
from .store import Store
from .orchestrator import Orchestrator
mcp=FastMCP("agent-control-center"); store=Store(settings.database); engine=Orchestrator(store); started=False
async def ensure():
    global started
    if not started:await engine.start();started=True
@mcp.tool()
async def submit_task(prompt:str,title:str="")->str:
    """Submit work to the lead agent and its specialist delegation pool."""
    await ensure();t=store.create(prompt,title or prompt[:80],["lead-orchestrator","specialist-pools"]);await engine.submit(t["id"]);return json.dumps({"task_id":t["id"],"status":"queued"})
@mcp.tool()
async def get_task(task_id:str)->str:
    """Read task state, result and execution events."""
    t=store.get(task_id)
    if not t:return "Task not found"
    t["events"]=store.events(task_id);return json.dumps(t,ensure_ascii=False)
@mcp.tool()
async def list_tasks(limit:int=20)->str:
    """List recent tasks."""
    return json.dumps(store.list(max(1,min(limit,100))),ensure_ascii=False)
@mcp.tool()
async def list_agent_pools(offset:int=0,limit:int=100)->str:
    """List virtual specialist identities (up to 5000)."""
    a=engine.agents();return json.dumps({"total":len(a),"agents":a[max(0,offset):max(0,offset)+min(500,limit)]})
@mcp.tool()
async def cancel_task(task_id:str)->str:
    """Cancel a task."""
    await engine.cancel(task_id);return json.dumps({"task_id":task_id,"cancelled":True})
def main():mcp.run(transport="stdio")
if __name__=="__main__":main()
