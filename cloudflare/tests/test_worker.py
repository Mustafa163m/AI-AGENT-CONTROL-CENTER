import asyncio
import json
from pathlib import Path
from types import SimpleNamespace, ModuleType
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

# The Workers runtime SDK binds to JavaScript globals and is intentionally not
# importable in CPython. Stub only the entrypoint base classes for unit tests;
# production compatibility is validated separately by PyWrangler.
workers_stub = ModuleType("workers")
class WorkerEntrypoint:
    pass
class WorkflowEntrypoint:
    pass
class AsgiStub:
    async def fetch(self, app, request, env):
        raise RuntimeError("ASGI runtime is only available inside Cloudflare Workers.")
workers_stub.WorkerEntrypoint = WorkerEntrypoint
workers_stub.WorkflowEntrypoint = WorkflowEntrypoint
workers_stub.asgi = AsgiStub()
sys.modules["workers"] = workers_stub

from worker import AgentTaskWorkflow, _github_repository, _public_http_url, _tool_args, app, password_hash


def test_tool_args_accepts_structured_json():
    assert _tool_args('{"query":"Iraq"}') == {"query": "Iraq"}
    assert _tool_args({"repository": "owner/repo"}) == {"repository": "owner/repo"}


def test_tool_args_rejects_non_object_json():
    with pytest.raises(ValueError):
        _tool_args('["not", "an", "object"]')


@pytest.mark.parametrize("url", [
    "file:///etc/passwd",
    "http://localhost/",
    "http://127.0.0.1/",
    "http://10.0.0.1/",
    "http://192.168.1.1/",
    "http://service.local/",
    "http://service.internal/",
])
def test_public_page_url_blocks_local_and_private_targets(url):
    with pytest.raises(ValueError):
        _public_http_url(url)


def test_public_page_url_accepts_https_hostname():
    assert _public_http_url("https://example.com/path") == "https://example.com/path"


def test_github_repository_enforces_allowlist():
    settings = SimpleNamespace(
        GITHUB_TOKEN="configured-token",
        GITHUB_ALLOWED_REPOSITORIES="owner/allowed, another/repo",
    )
    assert _github_repository({"repository": "owner/allowed"}, settings) == "owner/allowed"
    with pytest.raises(ValueError):
        _github_repository({"repository": "owner/other"}, settings)


def test_github_repository_requires_token():
    settings = SimpleNamespace(GITHUB_TOKEN="", GITHUB_ALLOWED_REPOSITORIES="")
    with pytest.raises(RuntimeError):
        _github_repository({"repository": "owner/repo"}, settings)


def test_password_hash_is_salted_and_deterministic():
    salt = "00112233445566778899aabbccddeeff"
    first = asyncio.run(password_hash("long-test-password", salt))
    assert first == asyncio.run(password_hash("long-test-password", salt))
    assert first != asyncio.run(password_hash("different-password", salt))


def test_durable_workflow_is_registered_and_configured():
    assert issubclass(AgentTaskWorkflow, WorkflowEntrypoint)
    config = json.loads(Path("wrangler.jsonc").read_text())
    assert "python_workers" in config["compatibility_flags"]
    assert "python_workflows" in config["compatibility_flags"]
    workflow = next(item for item in config["workflows"] if item["binding"] == "AGENT_TASK_WORKFLOW")
    assert workflow["class_name"] == "AgentTaskWorkflow"
    assert workflow["concurrency"]["limit"] == 8



def test_ios_api_contract_routes_exist():
    paths = {route.path for route in app.routes}
    expected = {
        "/api/health",
        "/api/auth/register",
        "/api/auth/login",
        "/api/auth/me",
        "/api/auth/logout",
        "/api/chat",
        "/api/tasks",
        "/api/tasks/{task_id}",
        "/api/tasks/{task_id}/retry",
        "/api/tasks/{task_id}/cancel",
        "/api/agents",
        "/api/runtime",
    }
    assert expected.issubset(paths)
