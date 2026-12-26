# Agent Control Center v4 — Cloudflare production runtime

This is the production Cloudflare runtime for v4. It is a native TypeScript Cloudflare Worker using D1 and Cloudflare Queues. The original Python/FastAPI Docker backend remains separately available for self-hosted deployments.

## Architecture

- Native TypeScript Worker handles the iOS REST API and integrations.
- D1 stores the owner account, hashed sessions, tasks, events, step results, retries, and execution leases.
- Cloudflare Queues deliver durable task-stage messages. Each message advances one persisted stage: plan, specialist/tool execution, or final synthesis.
- Atomic D1 admission control caps queued plus running tasks at `MAX_INFLIGHT_TASKS` (default 256, bounded to 10,000). A full queue returns HTTP 429 with `Retry-After`; it never silently accepts unbounded work.
- Queue consumers run with a configured concurrency of eight. The model provider has separate usage and rate limits.
- D1 leases prevent concurrent deliveries from processing the same task stage. Completed tool results are persisted before the specialist response, reducing duplicate external side effects after retries.
- Exhausted task deliveries are marked failed and routed to the dead-letter queue. The dead-letter consumer records the delivery and acknowledges it; the user can retry the failed task from iOS.
- A one-minute scheduled recovery scan re-enqueues active tasks whose lease or queue handoff appears stalled, closing the crash window between D1 state transitions and Queue sends. Queue leases and attempt IDs make duplicate recovery deliveries safe.
- The original Docker backend is not replaced.

## One-time Cloudflare resources

1. The deployment script looks for a D1 database named `agent-control-center-v4`; if it does not exist, it creates it in the same account.
2. It writes the actual database ID into the deployment checkout's `wrangler.jsonc`. The ID is not a secret.
3. It ensures both task and dead-letter Queues exist before deploying.
4. The Worker name is `agent-control-center-v4`.

## Workers Builds settings

Connect the repository and select branch `v4-development`.

- Root directory: `cloudflare`
- Build command: `npm install --no-audit --no-fund`
- Deploy command: `npm run deploy`
- Preview builds: disabled until separate preview D1 and Queue resources are provisioned.

The build API token must be scoped to this Cloudflare account and include Account permissions for Workers Scripts: Edit, D1: Edit, and Queues: Edit. Keep the token in the Cloudflare Workers Builds API-token field; never put it in GitHub files or chat.

## Secrets

Add these under Workers Builds → Build variables and secrets, selecting Secret for each:

Required:
- `AGENT_API_KEY`: a long, randomly generated server-owner key.
- `OPENROUTER_API_KEY`: the model-provider key used by the server.

Optional:
- `GITHUB_TOKEN`: enables GitHub repository, issue, branch, file, pull-request, release, and Actions tools. Restrict it to the intended repository and minimum permissions.
- `TAVILY_API_KEY`: enables web search.

The deployment script writes supplied secrets to a short-lived, permission-restricted temporary file and uploads them with `npx wrangler secret bulk <temporary-file>` after the Worker deployment succeeds. Required values are checked before provisioning/deployment. The temporary file is deleted immediately after the upload and is never committed. Values are never committed to the repository. Do not paste secret values into chat.

## Deployment and migrations

The deployment script runs type-checking and unit tests, validates required secrets, discovers or creates D1, ensures Queues exist, applies all pending D1 migrations, uploads runtime secrets, and deploys the Worker. It must run with a Cloudflare API token that has the required account permissions.

A successful build alone is not proof of readiness. The service is ready only when `/api/health` reports `ok: true`, D1's task schema is present, the Queue binding is available, and the model provider is configured.

## iOS API compatibility

The Worker implements the iOS contract: health, registration, login, current account, logout, chat, task creation/list/detail/retry/cancel, agent directory, and runtime metrics. Task and event data is persisted in D1. Task step history is preserved across retry attempts.

The server is designed as a personal single-owner control center. Registration is a one-time owner bootstrap protected by the server key; it is not an open multi-tenant signup service.

## Capacity and service limits

Cloudflare Free is not unlimited compute. Workers, D1, Queues, and the upstream model provider each impose separate quotas and rate limits. Monitor usage and configure `MAX_INFLIGHT_TASKS` and Queue concurrency to match the selected account tier and model-provider limits. The default 256 is a queue-admission ceiling, not a promise that 256 tasks execute simultaneously. Eight Queue consumers are configured; each task can require multiple model calls and queue messages.

## Feature boundaries

GitHub and web search are disabled until their respective optional secrets are supplied. Video generation is not connected; the API reports it as unavailable and must not claim to render video. GitHub write operations are restricted by the configured repository allowlist.
