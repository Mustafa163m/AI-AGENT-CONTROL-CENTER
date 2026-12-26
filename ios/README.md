# Agent Control Center — iOS v4.0.0

Native SwiftUI iPhone client for the Agent Control Center Cloudflare runtime. Minimum supported version: iOS 16.

## Included in v4

- Arabic, right-to-left chat-first interface with saved conversation history.
- Direct AI chat plus multi-stage tasks coordinated through durable Cloudflare Queue messages.
- Account registration and login; session tokens are stored in the iOS Keychain and checked on app launch.
- Server access key stored in the iOS Keychain; the OpenRouter provider key remains server-side and is never entered in the app.
- Live health, model, runtime and task-capacity information.
- Task history, events, specialist steps, persisted tool output, final reports, cancellation and retry.
- Agent identity directory with 5,000 logical role identities. This is not a claim of 5,000 simultaneously running workers; actual worker concurrency is shown separately.
- Appearance controls, accent colors, layout density and chat text scaling.

## v4 unsigned iPhone IPA

The workflow **Validate Agent Control Center v4 iOS** builds the simulator target and a real iPhoneOS arm64 app, verifies the executable and IPA archive, and uploads an artifact. On a push to `v4-development`, it also publishes the IPA to a GitHub Release.

The release asset is named `AgentControlCenter-v4-unsigned.ipa`.

**The IPA is unsigned.** It is a real iPhoneOS arm64 app bundle, but it is not ready to install directly. It must be re-signed with an appropriate Apple certificate and matching provisioning profile.

### One-time GitHub release permission

The workflow already requests only `contents: write`, which is required to create a GitHub Release. The repository currently rejects that permission with HTTP 403. To allow automatic release publishing:

1. Open the repository's **Settings**.
2. Go to **Actions → General**.
3. Under **Workflow permissions**, select **Read and write permissions**.
4. Save the setting.

The workflow's own `permissions` block still limits its token to repository contents; this setting does not require creating or sharing a personal access token. GitHub documents this repository-level default and the `contents: write` release permission. See [GitHub Actions repository settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository) and [workflow permissions](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax).

## Cloudflare backend

The native TypeScript Worker, D1 migrations, Queues, tests and deployment script are in `cloudflare/`.

For Workers Builds, use:

- Repository: `Mustafa163m/AI-AGENT-CONTROL-CENTER`
- Branch: `v4-development`
- Root directory: `cloudflare`
- Build command: `npm install --no-audit --no-fund`
- Deploy command: `npm run deploy`
- Preview builds: off until isolated preview resources are configured.

The deployment script validates the code, provisions or finds the D1 database and Queues, applies migrations, uploads runtime secrets with the Worker, deploys, and checks the live `/api/health` endpoint.

Required Workers Builds secrets:

- `AGENT_API_KEY`: server-owner key used by the app to bootstrap the first account.
- `OPENROUTER_API_KEY`: model-provider key used only by the server.

Optional secrets:

- `GITHUB_TOKEN`: GitHub integration; the Worker fails closed unless `GITHUB_ALLOWED_REPOSITORIES` explicitly lists the allowed repository.
- `TAVILY_API_KEY`: web search.

Never put provider keys in the iOS app, repository files, or chat. The Worker uses `MAX_CONCURRENCY` for consumer concurrency and `MAX_INFLIGHT_TASKS` for queue admission. Cloudflare Free has quotas and is not unlimited compute; the upstream model provider may also have separate limits or charges.

The backend has **not** been considered live until deployment succeeds and the live health check passes. A successful CI build alone does not prove deployment.

## Connect the iPhone app

After the Worker is deployed and its health check passes:

1. Open the app's Settings tab.
2. Enter the Worker HTTPS URL as the server address.
3. Enter the server-owner `AGENT_API_KEY` in the server access-key field.
4. Create the first account, then sign in. Later sessions use the saved Keychain session token.

Do not enter the OpenRouter key in the app. If the server URL or key changes, validate the connection from the app before submitting tasks.

## Feature boundaries

GitHub operations are limited to explicitly allowlisted repositories. Web search requires the optional Tavily secret. Video generation is not connected, so the app must not claim to render video. The logical agent directory does not represent 5,000 simultaneous compute workers.
