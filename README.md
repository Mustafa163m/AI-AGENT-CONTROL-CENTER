# Agent Control Center v4.0.0

A native SwiftUI iPhone control center connected to a durable AI task runtime. The v4 product consists of the iOS app in `ios/` and a native TypeScript Cloudflare Worker in `cloudflare/`.

## Product capabilities

- Arabic-first, right-to-left SwiftUI interface for iPhone (iOS 16+).
- AI chat that distinguishes direct conversation from multi-step work.
- Durable task orchestration using Cloudflare Queues, with D1-backed task, event, retry and step history.
- Specialist roles for planning, research, analysis, writing, coding, review and general work.
- 5,000 logical agent identities. This is a directory/pool of identities, not 5,000 simultaneous compute workers.
- Actual queue consumer concurrency is configured separately (default 8); task admission is bounded by `MAX_INFLIGHT_TASKS` (default 256).
- Account registration/login, server-owner bootstrap, hashed sessions and Keychain-backed iOS session storage.
- Live health/runtime metrics, task events, specialist outputs, final reports, cancellation and retry.
- Optional web search (Tavily) and repository-scoped GitHub operations.
- Appearance controls and persistent chat history.

## Repository layout

- `ios/`: native SwiftUI iPhone application and Xcode project.
- `cloudflare/`: production v4 TypeScript Worker, D1 migrations, Queues configuration, tests and deployment script.
- Python/FastAPI backend files outside `cloudflare/`: legacy self-hosted runtime retained for existing deployments; they are not the v4 Cloudflare runtime.

## Cloudflare production runtime

Connect this repository to Cloudflare Workers Builds and configure:

- Branch: `v4-development`
- Root directory: `cloudflare`
- Build command: `npm install --no-audit --no-fund`
- Deploy command: `npm run deploy`
- Preview builds: disabled until separate preview D1 and Queue resources are configured.

The deployment script runs TypeScript checks and unit tests, finds or creates the D1 database, ensures task and dead-letter Queues exist, applies versioned migrations, uploads runtime secrets with the Worker, deploys it, and verifies the live `/api/health` endpoint.

Required Workers Builds secrets (mark each as Secret):

- `AGENT_API_KEY`: long random server-owner key. Used by the app to bootstrap the first owner account.
- `OPENROUTER_API_KEY`: model-provider key, used only by the server.

Optional secrets:

- `GITHUB_TOKEN`: fine-grained GitHub integration token with only the necessary permissions.
- `TAVILY_API_KEY`: web-search provider key.

GitHub operations fail closed unless `GITHUB_ALLOWED_REPOSITORIES` explicitly names the permitted `owner/repository`. The project configuration currently restricts this to `Mustafa163m/AI-AGENT-CONTROL-CENTER`.

Do not put any secret in this repository, the iOS app, or ChatGPT messages. The app's server access-key field is for `AGENT_API_KEY`, never the OpenRouter key.

Cloudflare Free has product quotas and is not unlimited compute. The upstream model provider may impose separate rate limits or charges. A successful CI build is not proof that the backend is live: deployment is complete only after the Worker is deployed and the live health check reports `ok: true`.

## iOS build and unsigned IPA

Open `ios/AgentControlCenter.xcodeproj` in Xcode and build the `AgentControlCenter` scheme for an iPhone device.

The GitHub Actions workflow **Validate Agent Control Center v4 iOS** builds the simulator target and a real iPhoneOS arm64 app, verifies the IPA archive, and uploads a build artifact. On a push to `v4-development`, it also publishes `AgentControlCenter-v4-unsigned.ipa` to a GitHub Release.

The IPA is intentionally unsigned. It is a genuine iPhoneOS arm64 package, but it must be re-signed with an appropriate Apple certificate and matching provisioning profile before installation.

### One-time GitHub Release permission

The workflow requests `contents: write` to publish a Release. If GitHub returns HTTP 403, change the repository setting:

1. Open **Settings → Actions → General**.
2. Under **Workflow permissions**, select **Read and write permissions**.
3. Save.

The workflow's `permissions` block still narrows its token to repository contents. No personal access token needs to be shared in chat. See [GitHub's repository Actions settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository).

## Agent tools and limits

- GitHub tools are limited to the explicit repository allowlist.
- Web search and public-page retrieval require the optional Tavily key and are size-bounded.
- Video generation is not connected. The app and agent must not claim to have rendered a video.
- Queue concurrency, task admission, Cloudflare quotas and model-provider limits are separate constraints.

## Legacy Python backend

The original FastAPI/SQLite backend remains available for self-hosted use. Its Docker instructions and environment settings apply only to that legacy runtime. For the v4 Cloudflare deployment, follow [cloudflare/README.md](cloudflare/README.md). For the iPhone app and its account/session behavior, see [ios/README.md](ios/README.md).
