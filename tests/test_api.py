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
