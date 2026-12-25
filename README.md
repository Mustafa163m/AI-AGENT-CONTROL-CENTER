# AI Agent Control Center

Self-hosted lead-agent orchestration with specialist delegation, persistent tasks, a local dashboard/API, and an MCP interface for Claude Desktop.

## Included
- Lead orchestrator that plans bounded work and delegates specialist steps.
- Up to 5,000 stable logical specialist identities across planning, research, analysis, writing, coding, review, and general work.
- Real model inference through OpenRouter's OpenAI-compatible API.
- SQLite task history and event log.
- FastAPI dashboard and task API.
- MCP stdio tools for Claude Desktop.
- Optional Tavily web search and bounded public-page retrieval.

Important: 5,000 is the logical pool size, not 5,000 separate model processes or concurrent inference sessions. Actual model calls are capped by MAX_CONCURRENCY and provider quotas. Free model availability depends on provider offerings and limits.

## Run locally
Requires Python 3.11+.

~~~bash
python -m venv .venv
source .venv/bin/activate
pip install -e .
cp .env.example .env
~~~

Set OPENROUTER_API_KEY in the local .env file, then run:

~~~bash
agent-center
~~~

Open http://127.0.0.1:8787. To run with Docker, copy .env.example to .env, set the key, and run docker compose up --build.

## Connect Claude Desktop
Follow docs/CLAUDE_MCP.md. Claude connects to the local MCP process and can call submit_task, get_task, list_tasks, list_agent_pools, and cancel_task.

## Configuration
See .env.example. Key settings:
- OPENROUTER_API_KEY: model provider key.
- AGENT_MODEL: model identifier accepted by OpenRouter.
- AGENT_POOL_SIZE: logical identities, 1–5000.
- MAX_CONCURRENCY: simultaneous inference requests, 1–64.
- AGENT_API_KEY: optional API authentication.
- ENABLE_WEB_SEARCH=true and TAVILY_API_KEY: optional web search.

## Scope and safety
There is no universal access to every app or authenticated website. Each integration needs its own supported connector, credentials, and permissions. The initial build intentionally excludes unrestricted shell execution, login/CAPTCHA bypass, and unsupervised high-impact actions. See docs/ARCHITECTURE.md.

This is a functional initial foundation requiring local installation and configuration. It is not a hosted always-on service and does not guarantee paid-model performance for free.

## Native iPhone app

A SwiftUI iOS client is included in `ios/`. It provides a dashboard, task submission/history, agent list, and server settings. See [ios/README.md](ios/README.md) for Xcode build and signing steps.

The app is MIT-licensed with the rest of the repository. It has no artificial app-side task-attempt cap; model-provider quotas, rate limits, and billing still apply. The app requires the backend to be running at a network-reachable URL.
