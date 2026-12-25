from fastapi.testclient import TestClient
from agent.api import app

def test_health_endpoint():
    with TestClient(app) as client:
        response=client.get("/api/health")
        assert response.status_code==200
        data=response.json()
        assert data["ok"] is True
        assert data["pool_size"]==5000

def test_agent_pool_endpoint():
    with TestClient(app) as client:
        response=client.get("/api/agents?offset=4998&limit=10")
        assert response.status_code==200
        data=response.json()
        assert data["total"]==5000
        assert len(data["agents"])==2
        assert data["agents"][-1]["id"]=="agent-5000"

def test_dashboard_endpoint():
    with TestClient(app) as client:
        response=client.get("/")
        assert response.status_code==200
        assert "Agent Control Center" in response.text
