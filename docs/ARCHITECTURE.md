# Architecture and limitations

- Lead orchestrator: creates a bounded plan, delegates specialist steps, and synthesizes results.
- Specialist identities: configurable pool up to 5,000 stable virtual identities across planning, research, analysis, writing, coding, review, and general work.
- Actual inference: model requests are real calls to OpenRouter. MAX_CONCURRENCY caps simultaneous requests. 5,000 identities are not 5,000 independent model instances running concurrently.
- Persistence: SQLite task records and event history.
- Interfaces: FastAPI dashboard/API and MCP stdio for Claude Desktop.
- Tools: optional Tavily web search and bounded public-page retrieval.

## Security

There is no universal access to every app or authenticated website. Each integration requires its own connector, credentials, and permissions. Arbitrary shell execution, login bypass, CAPTCHA bypass, and unsupervised high-impact actions are intentionally excluded. Public-page retrieval blocks local/private targets and redirects. Keep the API on localhost unless secured with a proper reverse proxy and API key.

## Free-tier expectations

The control software can run locally at no software charge. Inference availability, free model access, rate limits, quality, and quotas are controlled by the model provider and can change. No implementation can guarantee paid-tier capability for free.

This is a functional initial foundation, not a claim of production-hardened autonomy. Add sandboxing and explicit approvals before enabling filesystem writes, shell commands, purchases, messaging, or other consequential operations.
