# Cloudflare Workers deployment (v4)

This is a separate Cloudflare-native runtime. It does not replace or break the Docker backend.
It uses Python Workers + FastAPI, D1 for persistent relational data, and Cloudflare Queues for durable task delivery.

## Required Cloudflare resources

Create these resources in the same Cloudflare account before deploying:

1. D1 database named `agent-control-center-v4`.
2. Queue named `agent-control-center-v4-tasks`.
3. Dead-letter queue named `agent-control-center-v4-dead-letter`.

The queue consumer is configured for one message per batch, five retries, and a dead-letter queue. Queue delivery is at-least-once; task processing checks persisted task state and stores progress in D1.

## Bind the D1 database

After creating the D1 database, copy its database ID into `cloudflare/wrangler.jsonc` replacing `REPLACE_WITH_D1_DATABASE_ID`. Do not invent an ID. Apply the migration:

```bash
cd cloudflare
uv run pywrangler d1 migrations apply agent-control-center-v4 --remote
```

## Worker secrets

Set these in Worker Settings → Variables and Secrets (as secrets, not plaintext variables):

- `AGENT_API_KEY`: a strong random server-owner key.
- `OPENROUTER_API_KEY`: the model provider key.
- `GITHUB_TOKEN`: optional; grant only the repository and Actions permissions needed for the intended agent tasks.
- `TAVILY_API_KEY`: optional; enables web search.

Optional secrets/variables:
- `GITHUB_TOKEN`: enables the same repository, issue, branch, file, pull-request, release, and Actions workflow tools used by the self-hosted backend.
- `TAVILY_API_KEY`: enables web search.
- `OPENROUTER_BASE_URL` and `AGENT_MODEL` are configured with production defaults in Wrangler.
- `GITHUB_ALLOWED_REPOSITORIES` is restricted to the project repository by default; expand deliberately when required.

Never paste secrets into GitHub files, chat, or the Wrangler config.

## Build and deploy

The Cloudflare Python Worker uses Python 3.13+ and `workers-py`. From this directory:

```bash
uv sync --group dev
uv run pywrangler dev
uv run pywrangler deploy
```

A Cloudflare deployment is not complete until the D1 ID is configured, migrations are applied, queues exist, secrets are set, the Worker publishes successfully, and `/api/health` reports both D1 and Queues as available.

## Current feature boundary

The Cloudflare runtime provides account auth, durable task records, queue-backed specialist execution, persisted step/event history, task retry/cancel, the iOS runtime contract, Tavily web search, public-page retrieval, and GitHub repository/issue/branch/file/pull-request/release/Actions operations. GitHub and web-search tools remain disabled until their corresponding Worker secrets are configured. Task leases are renewed during execution, and a one-minute scheduled trigger re-queues work abandoned by an interrupted Worker invocation.

Cloudflare Workers Free has finite daily request and per-invocation CPU limits. Network wait time does not count as CPU, but Python processing does. Free limits are not an unlimited compute server; monitor usage and provider quotas.
