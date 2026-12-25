# Agent Control Center — iOS

Native SwiftUI iPhone client for the Agent Control Center backend (minimum iOS 16).

## Features

- Live backend health and model status.
- Task creation with configurable step limits.
- Task search, status filters, auto-refresh, detailed results, event history, and cancellation.
- Paginated agent identity directory.
- Server URL and optional backend API key settings.
- Arabic, right-to-left interface with a polished dark control-room design.

## Unsigned IPA release

The GitHub Actions workflow **Build unsigned iOS IPA and publish release** builds the iPhone app without Apple signing credentials.

The repository now includes a committed Xcode project at `ios/AgentControlCenter.xcodeproj`, so the release workflow no longer needs to install XcodeGen or generate a project at run time.

1. Open the repository Actions tab.
2. Select **Build unsigned iOS IPA and publish release**.
3. Choose **Run workflow**, or push a change under `ios/`.
4. When the run succeeds, download `AgentControlCenter-unsigned.ipa` from the GitHub Release.

**Important:** an unsigned IPA is a package for re-signing, not an install-ready iPhone application. It must be signed using an appropriate Apple certificate and matching provisioning profile before installation.

## Build locally

Open `ios/AgentControlCenter.xcodeproj` in Xcode and build the AgentControlCenter target for an iOS device.

## Backend connection

The app needs a reachable backend URL in Settings. `127.0.0.1` means the iPhone itself, not your computer or cloud server. Deploy the Python service to a reachable HTTPS host for remote use. If `AGENT_API_KEY` is enabled on the server, enter that value in the app's backend API key field.

Never enter your OpenRouter key in the iOS app. Provider quotas, rate limits, and billing remain controlled by the provider and backend configuration.

## Agent counts

The agent directory exposes logical role identities. Actual worker concurrency is configured separately on the backend through `MAX_CONCURRENCY`; the app presents both values so they are not confused.
