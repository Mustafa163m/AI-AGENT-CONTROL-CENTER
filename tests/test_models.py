from agent.models import TaskRequest
from agent.orchestrator import Orchestrator
from agent.store import Store

def test_task_request_defaults():
    assert TaskRequest(prompt="Do research").max_steps==8

def test_task_request_max_steps():
    assert TaskRequest(prompt="Do work",max_steps=3).max_steps==3

def test_store_persists_task_and_step_limit(tmp_path):
    store=Store(str(tmp_path/"tasks.db"))
    task=store.create("Research a subject","Research",["lead"],max_steps=4)
    assert task["status"]=="queued"
    assert task["max_steps"]==4
    assert task["assigned_agents"]==["lead"]
    assert store.get(task["id"])["prompt"]=="Research a subject"
    assert store.events(task["id"])[0]["kind"]=="queued"

def test_store_updates_result(tmp_path):
    store=Store(str(tmp_path/"tasks.db"))
    task=store.create("Write a summary","Summary",[])
    store.update(task["id"],status="completed",result="Finished")
    result=store.get(task["id"])
    assert result["status"]=="completed"
    assert result["result"]=="Finished"

def test_agent_pool_is_logical_and_bounded():
    store=Store(":memory:")
    orchestrator=Orchestrator(store)
    agents=orchestrator.agents()
    assert len(agents)==5000
    assert agents[0]["id"]=="agent-0001"
    assert agents[-1]["id"]=="agent-5000"

def test_plan_is_limited_and_filters_invalid_entries():
    orchestrator=Orchestrator(Store(":memory:"))
    plan=orchestrator.parse('{"steps":[{"role":"researcher"},{"bad":true},null,{"role":"writer"}]}',2)
    assert len(plan)==2
    assert all(isinstance(step,dict) for step in plan)
