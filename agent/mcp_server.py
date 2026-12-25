import json
from mcp.server.fastmcp import FastMCP
from .config import settings
from .store import Store
from .orchestrator import Orchestrator

mcp=FastMCP("agent-control-center")
store=Store(settings.database)
engine=Orchestrator(store)
started=False

async def ensure_started():
    global started
    if not started:
        await engine.start()
        started=True

@mcp.tool()
async def submit_task(prompt:str,title:str="",max_steps:int=8)->str:
    """Submit work to the lead agent and its specialist delegation pool."""
    await ensure_started()
    task=store.create(prompt,title or prompt[:80],["lead-orchestrator","specialist-pools"],max_steps)
    await engine.submit(task["id"])
    return json.dumps({"task_id":task["id"],"status":"queued"},ensure_ascii=False)

@mcp.tool()
async def get_task(task_id:str)->str:
    """Read task state, final result, and execution events."""
    task=store.get(task_id)
    if not task:return "Task not found"
    task["events"]=store.events(task_id)
    return json.dumps(task,ensure_ascii=False)

@mcp.tool()
async def list_tasks(limit:int=20)->str:
    """List recent tasks."""
    return json.dumps(store.list(max(1,min(limit,100))),ensure_ascii=False)

@mcp.tool()
async def list_agent_pools(offset:int=0,limit:int=100)->str:
    """List virtual specialist identities (up to 5000)."""
    agents=engine.agents()
    start=max(0,offset);size=max(0,min(500,limit))
    return json.dumps({"total":len(agents),"agents":agents[start:start+size]},ensure_ascii=False)

@mcp.tool()
async def cancel_task(task_id:str)->str:
    """Cancel a queued or running task."""
    if not store.get(task_id):return "Task not found"
    await engine.cancel(task_id)
    return json.dumps({"task_id":task_id,"cancelled":True},ensure_ascii=False)

def main():mcp.run(transport="stdio")
if __name__=="__main__":main()
