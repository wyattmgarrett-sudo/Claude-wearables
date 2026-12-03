# Claude Wearables: context for Claude Code

The owner is building a wearable that lets them talk to Claude hands-free and lets Claude see through a body-worn camera.
Most of the design work happened in an earlier cloud session; this file carries over what matters.

## The project: `neckband/`
A "backwards sunglasses" U-band that wraps behind the neck: a flexible TPU band with two PETG pods on the front tips.
- **Left pod:** Seeed XIAO ESP32S3 Sense (camera + PDM mic + BLE), camera facing forward from chest height
- **Right pod:** 500 mAh LiPo (Adafruit #1578) + 6 mm talk button
- **Audio out:** the owner's regular earbuds/AirPods via the iPhone. The XIAO is BLE-only and can't be a Bluetooth headset.
- **iPhone app** connects over BLE, does speech-to-text on-device, sends the text (plus photos when needed) to Claude, and speaks the streamed reply.

Read `neckband/README.md` for setup steps and `neckband/docs/BLE_PROTOCOL.md` for the app↔firmware contract.
If you change the protocol, update all three places: `docs/BLE_PROTOCOL.md`, `firmware/src/protocol.h`, `ios/NeckbandAssistant/NeckbandProtocol.swift`.

## Status (as of 2026-12-03)
| Part | State |
|------|-------|
| `neckband/ios/` | Written, **never compiled**. It was written in a Linux container with no Xcode. Expect small compile errors on the first build, and fix them. |
| `neckband/firmware/` | Compiles cleanly with PlatformIO (pioarduino 61.04.00, Arduino-ESP32 4.0, NimBLE-Arduino 2.6.0 from git). Not yet run on hardware. µ-law codec passes `firmware/test/ulaw_test.c`. |
| `neckband/cad/` | Parametric OpenSCAD + exported STLs. Dimensions marked MEASURE are datasheet estimates and need caliper checks once the parts arrive. |
| Hardware | Parts being ordered (see `neckband/docs/SHOPPING_LIST.md`). Bambu Lab P2S + AMS printer arriving this month. |

## Ground rules for any session in this repo
- **Don't start building, installing, flashing, printing or running anything on your own.** Wait until the owner explicitly asks for a specific step.
- **Don't commit or push to git unless the owner explicitly says to.** The owner plans when code gets pushed.
- This project may be combined with context from other chats into a larger project. Ask before assuming scope.

## Planned next step (reference only: wait for the owner's go-ahead): build and install the iPhone app
The owner has an iPhone 17 and a MacBook Air. When asked, the steps are:
1. Check that Xcode is installed (`xcode-select -p`, `xcodebuild -version`). If it isn't, ask the owner to install it from the App Store. Don't try to script that install.
2. `brew install xcodegen` (install Homebrew first if it's missing, after asking), then `cd neckband/ios && xcodegen`.
3. Signing needs the owner's Apple ID added in Xcode → Settings → Accounts. The bundle ID prefix in `project.yml` is the placeholder `com.yourname.neckband`; change it to something unique. Get the Team ID from the owner or from Xcode, set `DEVELOPMENT_TEAM`, and build with `-allowProvisioningUpdates`.
4. Build for the connected device: `xcrun xctrace list devices` or `xcrun devicectl list devices` to find it, then `xcodebuild -project NeckbandAssistant.xcodeproj -scheme NeckbandAssistant -destination 'platform=iOS,id=<UDID>' -allowProvisioningUpdates build`. Install with `xcrun devicectl device install app --device <UDID> <path to .app>`.
5. The owner must do these on the phone: trust the computer, enable Developer Mode, trust the developer profile (Settings → General → VPN & Device Management), and paste their Anthropic API key into the app's Settings.
6. Test in **iPhone mode** first (the source switch at the top). Use the Settings → Hardware tests: camera, mic playback, speaker.

## Decisions already made (don't relitigate without reason)
- **Model:** `claude-opus-5-5`, effort `low` by default for fast spoken replies, with `fallbacks: "default"` and the beta header `server-side-fallback-2026-07-01`. Raw HTTP in `ClaudeClient.swift` (there's no official Swift SDK). API version header `2026-10-21`.
- **Claude decides when to look:** a `take_photo` tool, plus a manual "look + ask" button.
- **Audio over BLE:** 16 kHz G.711 µ-law, about 16 KB/s. Photos are chunked JPEGs, 800×600 by default.
- **CAD:** the band is TPU 95A HF, which is **not AMS-compatible on the P2S**, so feed it from the external spool and dry it first. Pods are PETG Basic, fit tests are PLA. The v0 design is deliberately boxy, for fit testing only.
- **Wire groove slot is 1.2 mm** so the 1.4 mm silicone wire snaps in.
- **Privacy:** the onboard LED lights whenever the mic streams or a photo is taken. Keep it that way.

## About the owner
- Has some soldering experience but would like YouTube tutorial pointers for the harder steps.
- Wants a sleek, good-looking final design (Jarvis-like, not "a chunk of hardware").
- Thinks big and is open to options; give a clear recommendation, not a long survey.
- Before buying anything or doing anything outward-facing, confirm with them.
