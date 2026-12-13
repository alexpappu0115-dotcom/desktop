# desktop for iOS

A native SwiftUI client for the self-hosted desktop remote access service. It lists your machines, connects by remote ID, and shows a remote session with touch and keyboard input. Multi-monitor hosts can be viewed as one arranged canvas or one screen at a time.

This is the first version of the app. The structure, models, state handling and input mapping are complete and tested. The network protocol, video decoding and media redirection are stubbed, so sessions currently run in an offline preview. See [What's stubbed](#whats-stubbed).

## Structure

~~~
ios/
├── project.yml             XcodeGen spec (the .xcodeproj is generated, not committed)
├── Desktop/                App target "Desktop" (product name "desktop")
│   ├── App/                App entry point and dependency wiring
│   ├── Machines/           Machine list, search, pull to refresh, connect by ID
│   ├── Session/            Session screen, display mode bar, remote screen, keyboard
│   ├── Settings/           Server settings
│   └── Info.plist
├── DesktopKit/Sources/     Framework "DesktopKit" with all app logic
│   ├── Config/             ServerConfig (servers and public server key)
│   ├── API/                ConsoleAPIClient, Peer model, MachineListViewModel
│   ├── Signaling/          RendezvousClient protocol and stub
│   ├── Session/            SessionStateMachine, SessionManager, SessionTransport
│   ├── Display/            DisplayLayout, DisplayMode, CoordinateMapper
│   ├── Input/              InputEvent, TouchInputMapper, KeyboardInputModel
│   ├── Video/              VideoFrameDecoder protocol and VideoToolbox stub
│   └── Media/              Camera and microphone redirection, audio session stubs
├── DesktopKitTests/        XCTest unit tests for DesktopKit
└── docs/user-guide.md      End-user guide
~~~

| Item | Value |
| --- | --- |
| Xcode scheme | `Desktop` |
| App target | `Desktop` (bundle `desktop.app`, display name "desktop") |
| Bundle ID | `com.platinumtechsolutions.desktop` (placeholder until signing) |
| Logic framework | `DesktopKit` |
| Test target | `DesktopKitTests` |
| Minimum iOS | 16.0 |
| CI workflow | `.github/workflows/ios.yml` |

## Architecture

- **ServerConfig** holds the ID server (`159.89.36.32:52155`), relay (`159.89.36.32:50485`), console API (`https://desktopc.alexfromfl.com`) and the server's public key. The key is public. No secrets live in the repository.
- **ConsoleAPIClient** is an async/await client behind the `ConsoleAPI` protocol. It fetches the machine list (ID, alias, hostname, platform, online). The console sits behind Cloudflare Access, so requests go through an `AccessCredentialProvider` whose real implementation (service token or interactive login) is still to do. Sign-in is a stub.
- **RendezvousClient** finds a route to a host (direct or relay). The stub returns a relay route from the config without network traffic.
- **SessionStateMachine** is a pure transition function: idle → connecting → authenticating (password prompt, three attempts) → connected → disconnected, with error and reset from anywhere. **SessionManager** drives it with the rendezvous client and a `SessionTransport`.
- **Display pipeline**: `VideoFrameDecoder` (VideoToolbox H.264/H.265 stub; VP9 noted as a TODO) and `RemoteScreenView`, which draws a placeholder per remote monitor.
- **Multi-monitor**: `DisplayLayout` takes the host's displays (ID, name, origin, size, scale, online) and computes the bounding box and normalized frames, including negative origins and vertical stacking. `DisplayMode` is either **All screens** (every monitor in one zoomable, scrollable canvas arranged like the host) or **Single screen** (one monitor, chosen from a picker). `CoordinateMapper` maps view points to host pixels in both modes, handling aspect fit, letterboxing, gaps between monitors, zoom and pan.
- **Input pipeline**: `TouchInputMapper` turns gestures into `InputEvent` values: tap = left click, two-finger tap = right click, long press and move = drag, two-finger pan = scroll wheel. Pinch zooms and one-finger pan scrolls the local view. `KeyboardInputModel` handles typed text, special keys and sticky Ctrl, Alt, Shift and Cmd. Events go to the host through `SessionTransport`.

## Building

You need a Mac with Xcode 15 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

~~~sh
brew install xcodegen
cd ios
xcodegen generate
open Desktop.xcodeproj
~~~

Run the tests from the command line:

~~~sh
xcodebuild test -project Desktop.xcodeproj -scheme Desktop \
  -destination 'platform=iOS Simulator,name=iPhone 16'
~~~

Use any iPhone simulator you have installed; `xcrun simctl list devices available` lists them.

## Continuous integration

`.github/workflows/ios.yml` runs on every push that changes `ios/**` or the workflow itself, and on manual dispatch. It uses GitHub-hosted `macos-latest` runners, which are free for this public repository. The job:

1. Selects the newest stable Xcode on the runner.
2. Fails if upstream product names appear anywhere under `ios/`.
3. Generates the project with XcodeGen.
4. Picks the newest available iPhone simulator and runs the unit tests.
5. Archives for generic iOS devices with code signing turned off.
6. Packages `desktop.app` into `Payload/` as `desktop-unsigned.ipa` and uploads it as the `desktop-unsigned-ipa` artifact.

The unsigned IPA is for inspection and later re-signing. It can't be installed on a device as is.

## What's stubbed

| Area | Status |
| --- | --- |
| Rendezvous protocol (protobuf over TCP/UDP, hole punching, relay request, server key check) | Stub, returns a relay route |
| Session transport (key exchange, password login, video and input messages) | Offline preview transport with a sample two-monitor host |
| Video decoding (VideoToolbox H.264/H.265; VP9 needs H.264 negotiation or a software decoder) | Stub; screens show placeholders |
| Console sign-in and Cloudflare Access credentials | Stub; the machine list shows an explanation and connect by ID still works |
| Camera redirection | Stub, reports unavailable |
| Microphone redirection | Stub, reports unavailable |
| Background audio (AVAudioSession category and interruptions) | Stub; Info.plist already declares the audio background mode |
| App icon | Not added yet |

Each stub documents the remaining work in its source file.

## Signing and distribution

Signing comes later, under the company's Apple Developer account. When the certificate, provisioning profile and App Store Connect API key are ready:

- Keep them in the owner's keys store. Never commit them to this repository, and never paste them into issues, pull requests or logs.
- Add them to CI as encrypted GitHub Actions secrets and import them into a temporary keychain during the job.
- Replace the placeholder bundle ID if needed, set the team in `project.yml`, and add an export step that produces a signed IPA for TestFlight.

## Branding

The app's display name is "desktop". Upstream product names must not appear in the app's UI, strings, icons or files under `ios/`; CI enforces this.
