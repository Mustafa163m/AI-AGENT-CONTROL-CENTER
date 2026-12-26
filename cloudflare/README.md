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

Optional secrets/variables:
- `OPENROUTER_BASE_URL` (default: https://openrouter.ai/api/v1)
- `AGENT_MODEL` (default: openrouter/auto)
- `GITHUB_TOKEN` (not yet used by the Cloudflare-native task worker).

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

This first Cloudflare runtime provides account auth, durable task records, durable queue delivery, specialist LLM steps, task history, retry/cancel, agent directory, runtime status, and the API routes used by the iOS client. It does not yet port the existing optional Tavily web-search and GitHub write/read tools into the Cloudflare queue consumer. The original Docker backend retains those integrations. Do not describe those integrations as available on the Cloudflare runtime until their Cloudflare-specific adapters are implemented and tested.

Cloudflare Workers Free has finite daily request and per-invocation CPU limits. Network wait time does not count as CPU, but Python processing does. Free limits are not an unlimited compute server; monitor usage and provider quotas.
