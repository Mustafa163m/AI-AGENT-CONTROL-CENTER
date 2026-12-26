# Agent Control Center v4 — Cloudflare production runtime

This is the production Cloudflare runtime for v4. It is a native TypeScript Cloudflare Worker using D1 and Cloudflare Queues (both supported without the Python Workers/Workflows beta). The original Python/FastAPI Docker backend remains separately available for self-hosted deployments.

## Architecture

- Native TypeScript Worker handles the iOS REST API and integrations.
- D1 stores accounts, hashed sessions, tasks, events, step results, retries, and execution leases.
- Cloudflare Queues (GA) deliver durable task-stage messages. Each message advances one persisted stage: plan, tool, specialist, or final synthesis.
- D1 leases prevent two deliveries from processing the same task stage simultaneously. Queue delivery is at-least-once; GitHub writes use replay checks where supported.
- A failed queue message is retried and eventually routed to the configured dead-letter queue. The task is marked failed and can be retried from the iOS app.
- The original Docker backend is not replaced.

## One-time Cloudflare resources

1. Create a D1 database named \`agent-control-center-v4\` in the same account.
2. Copy its actual database ID into \`wrangler.jsonc\`, replacing \`REPLACE_WITH_D1_DATABASE_ID\`. The ID is not a secret.
3. The deployment script creates the primary Queue if it does not exist. Wrangler provisions the dead-letter Queue from the consumer configuration.
4. The Worker name in the Cloudflare dashboard must match \`agent-control-center-v4\`.

## Workers Builds settings

Connect the repository and select branch \`v4-development\`.

- Root directory: \`cloudflare\`
- Build command: \`npm install --no-audit --no-fund && npm run typecheck && npm test\`
- Deploy command: \`npm run deploy\`
- Preview builds: keep disabled until a separate preview D1 database and Queue are provisioned.

The build API token must be scoped to this Cloudflare account and include Account permissions for Workers Scripts: Edit, D1: Edit, and Queues: Edit. Keep the token in the Cloudflare Workers Builds API-token field; never put it in GitHub files or chat.

## Build-time secrets that are copied to the Worker

Add these under Workers Builds → Build variables and secrets, selecting Secret for each:

Required:
- \`AGENT_API_KEY\`: a long, randomly generated server-owner key.
- \`OPENROUTER_API_KEY\`: the model-provider key used by the server.

Optional:
- \`GITHUB_TOKEN\`: enables GitHub repository, issue, branch, file, pull-request, release, and Actions tools. Restrict its repository and Actions permissions.
- \`TAVILY_API_KEY\`: enables web search.

The deployment script copies supplied secrets into the Worker using Wrangler secret bulk. The required secrets must be present for deployment to proceed. The values are never committed to the repository. Do not paste secret values into this chat.

Plaintext runtime configuration such as the model name and GitHub repository allowlist is kept in Wrangler configuration; credentials are not.

## Deploy and migrations

From the \`cloudflare\` directory, run:

\`\`\`bash
npm install
npm run typecheck
npm test
npm run deploy
\`\`\`

The deployment script verifies the D1 ID and required secrets, ensures the Queue exists, applies every pending D1 migration remotely, uploads runtime secrets, and then deploys the Worker.

A successful build alone is not proof of readiness. The deployment is considered ready only when \`/api/health\` reports \`ok: true\`, D1 is available, the Queue binding is present, and the model provider is configured.

## iOS API compatibility

The Worker implements the existing iOS contract: health, registration, login, current account, logout, chat, task creation/list/detail/retry/cancel, agent directory, and runtime metrics. Task and event data is persisted in D1. Task step history is kept separately for each retry attempt.

## Free-plan constraints

Cloudflare Free is not unlimited compute. Current documented limits include:
- Workers: 100,000 HTTP requests/day, 10 ms CPU per invocation, and 50 external subrequests per invocation.
- Queues: 10,000 operations/day across reads, writes, and deletes; 24-hour message retention on Free.
- D1: 5 million rows read/day, 100,000 rows written/day, 500 MB maximum per database, and 5 GB total account storage on Free.
- Queue consumer invocations have a maximum wall-clock duration of 15 minutes.
- The Worker uses an eight-consumer concurrency cap; the upstream model provider has separate rate and usage limits.

Each queue message incurs read/write/delete operations. The worker advances one stage per message, so the number of allowed tasks depends on the chosen step count; monitor Queue, D1, Worker, and model-provider usage before relying on the service for high-volume work.

## Feature boundaries

GitHub and web search are disabled until their respective optional secrets are supplied. Video generation is not connected; the API reports it as unavailable and must not claim to render video. GitHub write operations are restricted by the configured repository allowlist.
