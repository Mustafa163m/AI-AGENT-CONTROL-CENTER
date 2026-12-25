from types import SimpleNamespace
from fastapi.testclient import TestClient
from agent.api import app, engine
import agent.api as api_module


def test_health_endpoint():
    with TestClient(app) as client:
        response = client.get("/api/health")
        assert response.status_code == 200
        data = response.json()
        assert data["ok"] is True
        assert data["pool_size"] == 5000
        assert data["features"]["chat"] is bool(__import__("os").getenv("OPENROUTER_API_KEY", ""))


def test_chat_endpoint_answers_greeting(monkeypatch):
    async def fake_ask(messages):
        return '{"intent":"chat","reply":"هلا بيك! شنو نشتغل اليوم؟","title":""}'

    monkeypatch.setattr(engine.llm, "ask", fake_ask)
    monkeypatch.setattr(api_module, "settings", SimpleNamespace(
        api_key="test-model-key", host="127.0.0.1", github_token="", auth=""
    ))
    with TestClient(app) as client:
        response = client.post("/api/chat", json={"message": "هلا", "history": []})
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
