# Agent Control Center v4 — Engineering Plan

Version 4 is a functional redesign, not a cosmetic version bump. Development is isolated on the `v4-development` branch; the verified v3 release on `main` remains untouched.

## Product goals

1. **A real agent runtime** — distinguish logical agent identities from running workers; expose queue depth, active workers, concurrency, cancellation, retries, and per-step execution records. Never market 5,000 logical identities as 5,000 running AI processes.
2. **Phone-first operation** — make server setup understandable from an iPhone, provide a local-network connection workflow, persistent data checks, and clear foreground/background limitations. An iOS app cannot promise an always-on server after iOS suspends it.
3. **One control plane** — chat, task creation, task timeline, specialist teams, settings, and generated files must share the same task IDs and backend state.
4. **Honest capability reporting** — every integration reports configured / unavailable / failed states from actual backend configuration. No simulated tool success, fake agent activity, or fabricated server URL.
5. **Secure by default** — provider keys remain server-side; user/session secrets stay in Keychain or server-side secret storage; remote access requires HTTPS; no secrets in logs or repository.
6. **Verifiable releases** — run backend tests, Swift build, simulator launch smoke test, IPA structural checks, and publish a standalone unsigned IPA only after all required checks pass.

## Planned v4 workstreams

### A. Backend and orchestration
- Replace the current sequential specialist loop with an explicit, bounded team scheduler.
- Persist task steps, assignments, retries, timestamps, and structured tool results.
- Recover interrupted tasks safely after restart; distinguish interrupted from queued work.
- Add cancellation propagation, per-task limits, and concurrency visibility.
- Add tests for queue recovery, cancellation, concurrency limits, and provider failures.

### B. iPhone-first server setup
- Add a guided connection/setup screen that explains local iPhone address vs another device's LAN address.
- Provide a documented, tested path for running the Python backend from an iPhone-compatible runtime if its networking and package support pass a real test.
- Keep local-only and public-hosted modes separate. Do not claim that an iPhone-hosted service is always available in the background.
- Preserve SQLite data in a durable app-accessible location and expose backup/export before enabling destructive actions.

### C. Native iOS experience
- Introduce a control-room dashboard with real runtime/worker state.
- Improve task timeline with live step updates, retries, tool results, and cancellation.
- Add team templates and per-task specialist assignment controls.
- Add a file/output workspace with explicit download/export actions.
- Keep Arabic RTL as the primary interface and retain appearance accessibility controls.

### D. Reliability and security
- Add API schema/version negotiation and actionable connection diagnostics.
- Add health checks for model provider, database read/write, and optional integrations without exposing secrets.
- Validate authentication and authorization on every protected endpoint.
- Add regression tests for account isolation, invalid sessions, throttling, and secret redaction.

## Release gates

v4 is **not** considered complete until:
- backend tests pass on a clean environment;
- the app compiles for iPhoneOS arm64 and launches in an iPhone simulator;
- an end-to-end test creates a task, observes specialist steps, and receives a final result from a configured model provider;
- the iPhone server setup is tested on a real iPhone and its limitations are documented;
- the IPA is published as a standalone release asset and its unsigned status is clearly stated.

## Current known blockers carried from v3

- The backend source exists but no hosted server URL or server secret has been provisioned.
- The model provider key must be configured on the backend; the iOS app must never contain it.
- The previous IPA is unsigned and requires a valid signing/provisioning workflow before installation.
- The generated app icon has not yet been integrated into the asset catalog.

## Baseline

- v3 baseline commit: `4eeb14992a85abe193e4df8e61e3939dda19b242`
- v3 release: `ios-unsigned-v3.0.0-build-59`
- v4 development branch: `v4-development`
