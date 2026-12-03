# ClenchHub (Mac hub window)

A SwiftUI window on top of `../core` (ClenchCore). Shows:
- mode (Off / Listening / Paused) with Turn on/off and Pause/Resume buttons (same as the both-hand clenches)
- left and right band cards: connected, sensor OK, calibrated, battery, last clench
- **confirm before send**: when Claude proposes something that sends or buys, an orange card appears; nothing goes
  until a second go-ahead (clench or the Confirm button) within 10 s. Cancel = the cancel-all clench
- Claude's last reply and the 12 most recent events
- a collapsible live signal chart (ClenchCore `SignalChartView`); fake data while "pretend bands" is on. Real BLE calls `receive(signal:side:)`
- "Try it without hardware": fake bands and clenches, a button that makes Claude propose a text, optional API key

Run (needs Xcode on the Mac): `cd clench/hub && swift run ClenchHub`

## Status
**Not compiled.** Written in a container without Swift; expect small fixes on first build.
The Bluetooth layer is not written yet. When it is, it only needs to call `HubModel.receive(event:)`,
`receive(status:)` and `bandDisconnected(_:)`. The live signal chart is being built separately and is not touched here.
Speech uses the built-in macOS voice (AVSpeechSynthesizer) for now.
