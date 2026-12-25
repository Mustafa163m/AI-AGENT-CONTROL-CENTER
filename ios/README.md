# iOS app

Native SwiftUI client for the Agent Control Center API. Minimum iOS 16.

## Build on macOS

1. Install Xcode and XcodeGen.
2. From this directory run: `xcodegen generate`.
3. Open `AgentControlCenter.xcodeproj` in Xcode.
4. Select your Apple Developer team under Signing & Capabilities.
5. Set the bundle identifier to one registered for your signing account if needed.
6. Choose a connected iPhone or Any iOS Device, then Product → Archive.
7. In Organizer choose Distribute App and sign/export for your installation method.

The app needs a reachable backend URL in Settings. `127.0.0.1` means the iPhone itself, not your computer or cloud server. Deploy the Python service to a reachable HTTPS host for remote use. If `AGENT_API_KEY` is enabled on the server, enter that value in the app's API key field. Never enter your OpenRouter key in the iOS app.

The iOS client does not remove provider quotas, rate limits, or account billing. It does not impose an app-side task-attempt quota.
