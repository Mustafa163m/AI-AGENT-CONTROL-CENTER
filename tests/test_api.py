from fastapi.testclient import TestClient
from agent.api import app, engine, settings


def test_health_endpoint():
    with TestClient(app) as client:
        response = client.get("/api/health")
        assert response.status_code == 200
        data = response.json()
        assert data["ok"] is True
        assert data["pool_size"] == 5000
        assert data["features"]["chat"] is bool(__import__("os").getenv("OPENROUTER_API_KEY", ""))
        assert isinstance(data["authentication_required"], bool)


def test_chat_endpoint_answers_greeting(monkeypatch):
    async def fake_ask(messages):
        return '{"intent":"chat","reply":"هلا بيك! شنو نشتغل اليوم؟","title":""}'

    monkeypatch.setattr(engine.llm, "ask", fake_ask)
    previous_key = settings.api_key
    object.__setattr__(settings, "api_key", "test-model-key")
    try:
        with TestClient(app) as client:
            response = client.post("/api/chat", json={"message": "هلا", "history": []})
    finally:
        object.__setattr__(settings, "api_key", previous_key)
    assert response.status_code == 200
    data = response.json()
    assert data["kind"] == "chat"
    assert "هلا بيك" in data["reply"]
    assert data["task"] is None


def test_agent_pool_endpoint():
    with TestClient(app) as client:
        response = client.get("/api/agents?offset=4998&limit=10")
        assert response.status_code == 200
        data = response.json()
        assert data["total"] == 5000
        assert len(data["agents"]) == 2
        assert data["agents"][-1]["id"] == "agent-5000"


def test_dashboard_endpoint():
    with TestClient(app) as client:
        response = client.get("/")
        assert response.status_code == 200
        assert "Agent Control Center" in response.text



def test_chat_requires_model_key():
    previous_key = settings.api_key
    object.__setattr__(settings, "api_key", "")
    try:
        with TestClient(app) as client:
            response = client.post("/api/chat", json={"message": "هلا", "history": []})
        assert response.status_code == 503
        assert "OPENROUTER_API_KEY" in response.text
    finally:
        object.__setattr__(settings, "api_key", previous_key)


def test_github_actions_tools_are_registered():
    from agent.tools import TOOLS

    assert "github_dispatch_workflow" in TOOLS
    assert "github_list_workflow_runs" in TOOLS
    assert "github_get_workflow_run" in TOOLS
    assert "github_workflow_artifacts" in TOOLS
    assert "github_wait_workflow_run" in TOOLS


def test_github_workflow_wait_returns_artifact_links(monkeypatch):
    import json
    import asyncio
    from agent import tools

    async def fake_github(method, endpoint, payload=None, params=None):
        if endpoint.endswith("/actions/runs/42"):
            return {
                "id": 42,
                "name": "Build iPhone app",
                "status": "completed",
                "conclusion": "success",
                "html_url": "https://github.com/example/repo/actions/runs/42",
            }
        if endpoint.endswith("/actions/runs/42/artifacts"):
            return {
                "artifacts": [{
                    "name": "iPhone IPA",
                    "size_in_bytes": 900000,
                    "expired": False,
                    "archive_download_url": "https://api.github.com/repos/example/repo/actions/artifacts/77/zip",
                }]
            }
        raise AssertionError(f"Unexpected GitHub API endpoint: {endpoint}")

    monkeypatch.setattr(tools, "_github", fake_github)
    result = asyncio.run(tools.github_wait_workflow_run(json.dumps({
        "repository": "example/repo",
        "run_id": 42,
        "wait_seconds": 0,
    })))
    data = json.loads(result)
    assert data["status"] == "completed"
    assert data["conclusion"] == "success"
    assert data["artifacts"][0]["name"] == "iPhone IPA"
    assert data["artifacts"][0]["download_page_url"].endswith("/actions/runs/42/artifacts")
    assert data["artifacts"][0]["archive_download_url"].endswith("/actions/artifacts/77/zip")


def test_github_repository_allowlist(monkeypatch):
    import pytest
    from agent import tools

    previous = tools.settings.github_allowed_repositories
    object.__setattr__(tools.settings, "github_allowed_repositories", ("owner/allowed",))
    try:
        assert tools._repo({"repository": "owner/allowed"}) == "owner/allowed"
        with pytest.raises(ValueError, match="outside GITHUB_ALLOWED_REPOSITORIES"):
            tools._repo({"repository": "owner/other"})
    finally:
        object.__setattr__(tools.settings, "github_allowed_repositories", previous)


def test_github_dispatch_waits_for_final_result(monkeypatch):
    import asyncio
    import json
    from datetime import datetime, timezone
    from agent import tools

    async def fake_github(method, endpoint, payload=None, params=None):
        if method == "POST" and endpoint.endswith("/dispatches"):
            return {}
        if method == "GET" and endpoint.endswith("/actions/workflows/build.yml/runs"):
            return {
                "workflow_runs": [{
                    "id": 1234,
                    "event": "workflow_dispatch",
                    "head_branch": "main",
                    "created_at": datetime.now(timezone.utc).isoformat(),
                    "html_url": "https://github.com/owner/repo/actions/runs/1234",
                }]
            }
        raise AssertionError(f"Unexpected GitHub API call: {method} {endpoint}")

    async def fake_wait(raw):
        args = json.loads(raw)
        assert args["run_id"] == 1234
        return json.dumps({
            "run_id": 1234,
            "status": "completed",
            "conclusion": "success",
            "artifacts": [{"name": "video-output"}],
        })

    monkeypatch.setattr(tools, "_github", fake_github)
    monkeypatch.setattr(tools, "github_wait_workflow_run", fake_wait)
    raw = json.dumps({
        "repository": "owner/repo",
        "workflow": "build.yml",
        "ref": "main",
        "wait_seconds": 0,
    })
    result = asyncio.run(tools.github_dispatch_workflow(raw))
    data = json.loads(result)
    assert data["dispatched"] is True
    assert data["status"] == "completed"
    assert data["conclusion"] == "success"
    assert data["artifacts"][0]["name"] == "video-output"



def test_account_register_login_and_logout(monkeypatch, tmp_path):
    import uuid
    from agent import api as api_module
    from agent.store import Store

    monkeypatch.setattr(api_module, "store", Store(str(tmp_path / "account-test.db")))
    previous_auth = settings.auth
    previous_host = settings.host
    object.__setattr__(settings, "auth", "")
    object.__setattr__(settings, "host", "127.0.0.1")
    email = f"v3-{uuid.uuid4().hex}@example.com"
    password = "correct-horse-battery-staple"
    try:
        with TestClient(app) as client:
            created = client.post("/api/auth/register", json={"email": email, "password": password})
            assert created.status_code == 200
            assert created.json()["created"] is True

            duplicate = client.post("/api/auth/register", json={"email": email, "password": password})
            assert duplicate.status_code == 409

            login = client.post("/api/auth/login", json={"email": email, "password": password})
            assert login.status_code == 200
            token = login.json()["access_token"]
            assert len(token) > 30

            headers = {"X-Agent-Key": token}
            me = client.get("/api/auth/me", headers=headers)
            assert me.status_code == 200
            assert me.json()["email"] == email

            logout = client.post("/api/auth/logout", headers=headers)
            assert logout.status_code == 200
            expired = client.get("/api/auth/me", headers=headers)
            assert expired.status_code == 401

            wrong_password = client.post("/api/auth/login", json={"email": email, "password": "wrong-password"})
            assert wrong_password.status_code == 401
    finally:
        object.__setattr__(settings, "auth", previous_auth)
        object.__setattr__(settings, "host", previous_host)


def test_runtime_endpoint_reports_real_worker_and_queue_metrics():
    with TestClient(app) as client:
        response = client.get("/api/runtime")
        assert response.status_code == 200
        data = response.json()
        assert data["api_version"] == "4.0.0-dev"
        runtime = data["runtime"]
        assert runtime["worker_kind"] == "asyncio-coroutine"
        assert runtime["worker_coroutines"] == settings.concurrency
        assert runtime["max_concurrency"] == settings.concurrency
        assert runtime["logical_agent_identities"] == settings.pool_size
        assert isinstance(runtime["active_tasks"], int)
        assert isinstance(runtime["queued_tasks"], int)
        assert runtime["max_inflight_tasks"] >= runtime["max_concurrency"]
        assert runtime["inflight_tasks"] == runtime["active_tasks"] + runtime["queued_tasks"]
        assert runtime["available_task_slots"] >= 0


def test_task_steps_are_persisted_in_order(tmp_path):
    from agent.store import Store

    store = Store(str(tmp_path / "steps.db"))
    task = store.create("Build a feature", "Feature", ["lead-orchestrator"], 3)
    first = store.create_step(task["id"], 1, "coder-01", "coder", "Implement the feature", "none")
    second = store.create_step(task["id"], 2, "reviewer-02", "reviewer", "Review the change", "none")
    store.update_step(first, status="completed", result="Implementation finished", started_at="2026-12-26T10:00:00+00:00", completed_at="2026-12-26T10:01:00+00:00")
    store.update_step(second, status="running", started_at="2026-12-26T10:02:00+00:00")

    steps = store.steps(task["id"])
    assert [step["ordinal"] for step in steps] == [1, 2]
    assert steps[0]["status"] == "completed"
    assert steps[0]["result"] == "Implementation finished"
    assert steps[1]["status"] == "running"
    assert steps[1]["agent_id"] == "reviewer-02"


def test_interrupted_steps_are_marked_and_retry_ordinals_continue(tmp_path):
    from agent.store import Store

    store = Store(str(tmp_path / "recovery.db"))
    task = store.create("Recover this task", "Recovery", ["lead-orchestrator"], 4)
    first = store.create_step(task["id"], 1, "coder-01", "coder", "First attempt", "none")
    store.update_step(first, status="running", started_at="2026-12-26T10:00:00+00:00")
    store.interrupt_unfinished_steps(task["id"])
    second = store.create_step(task["id"], 1, "coder-01", "coder", "Retry attempt", "none")

    steps = store.steps(task["id"])
    assert steps[0]["status"] == "interrupted"
    assert steps[1]["ordinal"] == 2
    assert steps[1]["status"] == "planned"


def test_failed_task_retry_endpoint(monkeypatch, tmp_path):
    import asyncio
    from fastapi.testclient import TestClient
    from agent import api as api_module
    from agent.store import Store

    test_store = Store(str(tmp_path / "retry.db"))
    task = test_store.create("Retry this task", "Retry", ["lead-orchestrator"], 2)
    test_store.update(task["id"], status="failed", error="temporary failure")

    async def fake_submit(task_id):
        assert task_id == task["id"]

    monkeypatch.setattr(api_module, "store", test_store)
    monkeypatch.setattr(api_module.engine, "submit", fake_submit)
    with TestClient(api_module.app) as client:
        response = client.post(f"/api/tasks/{task['id']}/retry")
    assert response.status_code == 200
    assert response.json()["status"] == "queued"
    assert response.json()["error"] is None


def test_orchestrator_rejects_work_when_capacity_is_full(monkeypatch):
    import asyncio
    import pytest
    from agent import orchestrator as orchestrator_module

    previous_limit = settings.max_inflight_tasks
    previous_queue = engine.queue
    previous_active = engine.active
    object.__setattr__(settings, "max_inflight_tasks", 1)
    engine.queue = asyncio.Queue()
    engine.active = {}
    engine.queue.put_nowait("already-queued")
    try:
        with pytest.raises(orchestrator_module.QueueSaturated):
            asyncio.run(engine.submit("new-task"))
    finally:
        engine.queue = previous_queue
        engine.active = previous_active
        object.__setattr__(settings, "max_inflight_tasks", previous_limit)
