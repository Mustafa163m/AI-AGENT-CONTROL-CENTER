# Agent Control Center v4 — server capacity and deployment truth

## What is now protected

- A single backend process accepts at most `MAX_INFLIGHT_TASKS` queued + active tasks (default 256).
- Submissions beyond that budget are rejected with HTTP 429 and a `Retry-After: 10` hint instead of silently growing an unbounded in-memory queue.
- `GET /api/runtime` reports active workers, queued tasks, in-flight work, capacity, remaining slots, and saturation.
- `MAX_CONCURRENCY` controls actual simultaneous inference calls (1–64); logical agent identities are not running processes.

## What this does not solve yet

This repository currently uses a process-local asyncio queue and SQLite. It is a single-instance design. Increasing Docker replicas or starting multiple Uvicorn workers would create separate queues and can cause inconsistent task ownership. SQLite also is not the right shared write store for a high-volume multi-instance service. No load-test result or production host has been provisioned, so no requests-per-second promise is made.

## Required architecture for genuinely high request volume

1. HTTPS reverse proxy / API gateway with per-account and per-IP rate limits.
2. Shared PostgreSQL persistence with migrations and connection pooling.
3. Redis-backed durable task queue with idempotent job IDs and worker leases.
4. Separate API and worker services; scale workers independently.
5. Provider-aware concurrency limits, retry/backoff for 429/5xx, timeouts, and circuit breakers.
6. Metrics, structured logs with secret redaction, health/readiness checks, and load tests at agreed target concurrency.
7. Backups and persistent storage, plus secrets held only in the host's secret manager.

## iPhone-hosted mode

The iPhone can be used as a local development host while the runtime app remains active and iOS permits it. It is not a reliable always-on public server: iOS may suspend the hosting app, mobile network reachability changes, and device CPU/network/battery limits apply. For public high-volume traffic, deploy the backend to a persistent server environment; the iPhone app should be a client, not the production server.
