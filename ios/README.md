# Agent Control Center — iOS

Native SwiftUI iPhone client for the Agent Control Center backend (minimum iOS 16, release version 1.2.0).

## Features

- A chat-first AI assistant backed by the OpenRouter model configured on the server; ordinary messages receive direct replies and multi-step requests are queued as tracked agent tasks. Chat/task availability is reported from the actual backend key configuration, not guessed by the app.
- Live backend health and model status.
- Task creation with configurable step limits.
- Task search, status filters, auto-refresh, detailed results, event history, cancellation, and task-result reports inside chat.
- Animated chat navigation, saved conversation history, and clickable Markdown links returned in task reports.
- Paginated agent identity directory.
- Server URL and optional backend API key settings.
- Arabic, right-to-left interface with a polished dark control-room design.

## Unsigned IPA release

The GitHub Actions workflow **Build, launch-test, and publish unsigned iPhone IPA** first builds and launches the app in an iPhone Simulator, then builds an arm64 iPhoneOS app and verifies the executable and IPA bundle before publishing. The workflow also stores a simulator screenshot as a separate validation artifact. The IPA is intentionally unsigned.

The repository now includes a committed Xcode project at `ios/AgentControlCenter.xcodeproj`, so the release workflow no longer needs to install XcodeGen or generate a project at run time.

1. Open the repository Actions tab.
2. Select **Build, launch-test, and publish unsigned iPhone IPA**.
3. Choose **Run workflow**, or push a change under `ios/`.
4. When the run succeeds, download `AgentControlCenter-unsigned.ipa` from the GitHub Release.

**Important:** an unsigned IPA is a package for re-signing, not an install-ready iPhone application. It must be signed using an appropriate Apple certificate and matching provisioning profile before installation.

## Build locally

Open `ios/AgentControlCenter.xcodeproj` in Xcode and build the AgentControlCenter target for an iOS device.

## Backend connection

The backend source and a guided Docker setup helper are included in the repository. Follow [DEPLOYMENT.md](../DEPLOYMENT.md) or run `bash scripts/setup-backend.sh` from the repository root on a computer with Docker. This creates a private `.env`, asks for the OpenRouter key, generates the backend access key, starts the service, and prints the LAN address when available.



The app needs a reachable backend URL in Settings. `127.0.0.1` means the iPhone itself, not your computer or cloud server. Deploy the Python service to a reachable HTTPS host for remote use. If `AGENT_API_KEY` is enabled on the server, enter that value in the app's backend API key field.

Never enter your OpenRouter key in the iOS app. Provider quotas, rate limits, and billing remain controlled by the provider and backend configuration.

## Agent counts

The agent directory exposes logical role identities. Actual worker concurrency is configured separately on the backend through `MAX_CONCURRENCY`; the app presents both values so they are not confused.


## Chat and execution boundaries

The chat endpoint separates normal conversation from multi-step tasks. For example, a greeting is answered directly by the configured language model; a request to build or research something is submitted to the orchestrator and the app tracks its task status until a final report is returned. Current platform tools include optional web search/page retrieval and GitHub repository/issue/branch/file/pull-request operations. No video-rendering provider is connected in this version, so the app must not claim to have rendered a video; connect a supported video-generation service before requesting finished video files.

The IPA release is deliberately unsigned. The signed-release workflow now fails instead of showing a misleading green success when Apple signing secrets are absent. A device-installable signed IPA requires a valid distribution certificate and a provisioning profile that includes the target device (or another appropriate distribution method).
