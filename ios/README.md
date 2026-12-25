# Agent Control Center — iOS

A native SwiftUI client for the Agent Control Center backend (minimum iOS 16).

## Features

- Live server health and model status.
- Task creation with a title and configurable step limit.
- Task search, status filters, automatic refresh, detailed results, event history, and cancellation.
- Agent identity directory with paginated loading.
- Server URL and optional backend API key settings.
- Arabic, right-to-left interface with a dark control-room layout.

## Unsigned IPA build

The repository workflow named **Build unsigned iOS IPA and publish release** builds a device-targeted IPA on GitHub Actions without an Apple certificate or provisioning profile.

1. Open the repository Actions tab.
2. Select **Build unsigned iOS IPA and publish release**.
3. Use Run workflow or push a change under ios/.
4. After a successful run, find AgentControlCenter-unsigned.ipa in the GitHub Release and workflow artifacts.

**Important:** an unsigned IPA is a build package, not an install-ready signed app. It must be re-signed with an appropriate Apple certificate and matching provisioning profile before installation on an iPhone. This workflow intentionally does not use signing secrets.

## Build locally on macOS

1. Install Xcode and XcodeGen.
2. Run the command cd ios && xcodegen generate.
3. Open AgentControlCenter.xcodeproj in Xcode.
4. Build for a connected device or Any iOS Device.

## Backend connection

The app needs a reachable backend URL in Settings. 127.0.0.1 means the iPhone itself, not your computer or cloud server. Deploy the Python service to a reachable HTTPS host for remote use. If AGENT_API_KEY is enabled on the server, enter that value in the app's backend API key field.

Never enter your OpenRouter key in the iOS app. The iOS client does not remove provider quotas, rate limits, or account billing, and does not impose an app-side task-attempt quota.

## Agent counts

The agent directory exposes logical role identities. Actual worker concurrency is configured separately on the backend through MAX_CONCURRENCY; the app shows both values to avoid conflating them.
