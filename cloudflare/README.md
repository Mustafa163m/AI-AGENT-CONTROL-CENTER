# Cloudflare Workers deployment (v4)

This is the production Cloudflare runtime for v4. It does not replace or break the Docker backend.
It uses Python Workers + FastAPI, D1 for persistent relational data, and Cloudflare Workflows for durable multi-step agent execution. Workflows persist each step, support step-level retries, and can continue across long waits without holding a single request open.

## Required Cloudflare resources

Create the D1 database named `agent-control-center-v4` in the same Cloudflare account before deploying. The Workflow is provisioned by the Wrangler configuration; no manually created Queue or dead-letter queue is required.

The Workflow definition is configured with an eight-instance concurrency limit. Each planning, tool, specialist, and final-synthesis stage is a durable Workflow step. The D1 task row stores the current Workflow instance ID so stale executions cannot overwrite a later retry.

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
- `GITHUB_TOKEN`: optional; enables repository, issue, branch, file, pull-request, release, and Actions workflow tools. Grant only the repository and Actions permissions required.
- `TAVILY_API_KEY`: optional; enables web search.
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

A Cloudflare deployment is not complete until the D1 ID is configured, migrations are applied, secrets are set, the Worker and Workflow publish successfully, and `/api/health` reports D1 and Workflow orchestration as available.

## Current feature boundary

The Cloudflare runtime provides account auth, durable task records, Workflow-backed specialist execution, persisted step/event history with distinct attempt history across retries, task retry/cancel, the iOS runtime contract, Tavily web search, public-page retrieval, and GitHub repository/issue/branch/file/pull-request/release/Actions operations. GitHub and web-search tools remain disabled until their corresponding Worker secrets are configured. Workflow step state is persisted by Cloudflare and the application result/event history is persisted in D1.

Cloudflare Workers Free has finite quotas. Current documented Workflow limits are 100,000 Workflow executions per day shared with the Workers daily limit, 100 concurrent Workflow instances per account, up to 1,024 steps per Workflow, 10 ms CPU time per step, and 3 days of retained completed Workflow state. The configured per-Workflow concurrency cap is 8. These are service limits, not unlimited compute. Model-provider quotas and optional search-provider quotas are separate. Verify the current Cloudflare limits before making capacity commitments.
