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
- Conversational `/api/chat` endpoint that answers greetings and ordinary questions, or queues multi-step work.
- Optional GitHub integration for repository inspection, branch creation, text-file commits, issues, pull requests, workflow dispatch/status, bounded run waiting, release assets, and Actions artifact links.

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

Open http://127.0.0.1:8787 locally. For iPhone access on the same Wi-Fi, set OPENROUTER_API_KEY and a long random AGENT_API_KEY in .env, keep HOST=0.0.0.0, then run docker compose up --build -d. Docker publishes port 8787 on the host network and keeps SQLite data in a named persistent volume. Find the computer's LAN IPv4 address and enter http://<computer-LAN-IP>:8787 in the iPhone app, together with the same AGENT_API_KEY. Use HTTPS for access over the public internet. Non-loopback hosts and GitHub integration are rejected unless AGENT_API_KEY is configured.

## Connect Claude Desktop
Follow docs/CLAUDE_MCP.md. Claude connects to the local MCP process and can call submit_task, get_task, list_tasks, list_agent_pools, and cancel_task.

## Configuration
See .env.example. Key settings:
- OPENROUTER_API_KEY: model provider key.
- AGENT_MODEL: model identifier accepted by OpenRouter.
- AGENT_POOL_SIZE: logical identities, 1–5000.
- MAX_CONCURRENCY: simultaneous inference requests, 1–64.
- AGENT_API_KEY: optional API authentication for mobile/backend calls.
- GITHUB_TOKEN: optional fine-grained GitHub token with only the repository permissions you need (Metadata read, Contents read/write, Issues read/write, Pull requests read/write, Actions read/write if you want the agent to start workflows).
- GITHUB_ALLOWED_REPOSITORIES: optional comma-separated owner/repo allowlist. The example limits agent operations to this project repository; add another repository explicitly when needed.
- ENABLE_WEB_SEARCH=true and TAVILY_API_KEY: optional web search.

The mobile chat sends conversation messages to `/api/chat`. Multi-step requests become tracked tasks; the iOS client polls task state and displays the final report. Actual work is limited to configured integrations. Video generation is not included until a supported video provider is connected; a written concept or storyboard must never be presented as a rendered video.

## Scope and safety
There is no universal access to every app or authenticated website. Each integration needs its own supported connector, credentials, and permissions. The initial build intentionally excludes unrestricted shell execution, login/CAPTCHA bypass, and unsupervised high-impact actions. See docs/ARCHITECTURE.md.

This is a functional initial foundation requiring local installation and configuration. It is not a hosted always-on service and does not guarantee paid-model performance for free.

## Version 1.2.0 — backend + iPhone package

The backend service is part of this repository and can be started with `bash scripts/setup-backend.sh` on a computer with Docker. It securely prompts for the OpenRouter key, generates `AGENT_API_KEY`, starts the FastAPI service, and checks its health. Then follow [DEPLOYMENT.md](DEPLOYMENT.md) to connect the iPhone on the same Wi-Fi or deploy the container to a persistent HTTPS host. A release ZIP contains both the iOS project and the backend source; it does not itself host a cloud server.

## Native iPhone app

A native SwiftUI iOS client is included in `ios/`. It provides an AI chat-first home screen, task progress and final reports, dashboard, task history, agent list, and server settings. See [ios/README.md](ios/README.md) for Xcode build and signing steps.

The app is MIT-licensed with the rest of the repository. It has no artificial app-side task-attempt cap; model-provider quotas, rate limits, and billing still apply. The app requires the backend to be running at a network-reachable URL.


## Server capacity and scaling (v4)

The backend applies admission control: it reports active/queued/in-flight work and rejects new tasks with HTTP 429 when `MAX_INFLIGHT_TASKS` is reached. This protects a single process from unbounded task buildup; it does **not** mean the server can run that many tasks simultaneously. Actual concurrent model calls are limited by `MAX_CONCURRENCY` and the model provider's rate limits and account quota. The current SQLite + in-memory asyncio queue design is single-instance and is not horizontally scalable. Do not increase replica count or advertise high-volume capacity until the task queue and persistence layer are migrated to shared production services (for example, PostgreSQL plus Redis-backed workers), then load-tested behind HTTPS and a rate-limiting gateway. Running this backend on an iPhone is for local/testing use only; iOS may suspend it and it is not a reliable public always-on host.
