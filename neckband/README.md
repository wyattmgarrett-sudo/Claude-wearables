# Neckband: a wearable Claude with eyes and ears

A U-shaped band that wraps behind your neck like backwards sunglasses. A camera and mic sit on one tip, and a battery and talk button on the other.
Your iPhone connects to it over Bluetooth, sends what you say (and, when needed, what you see) to Claude, and speaks the answer through your earbuds.

```
 Neckband (XIAO ESP32S3 Sense)            iPhone app                         Claude API
 camera ── photo (JPEG chunks) ──BLE──▶  reassemble ─┐
 mic ──── 16 kHz µ-law audio ────BLE──▶  speech-to-text ──▶  question (+ photo) ──▶ claude-opus-5-5
 button ─ talk / look+ask ───────BLE──▶  push-to-talk   ◀──  streamed reply  ◀──  (can call take_photo)
                                         text-to-speech ──▶ AirPods / earbuds
```

| Folder | What's in it | Status |
|--------|--------------|--------|
| `ios/` | iPhone test app (SwiftUI) | Written. I couldn't compile it here (no Mac in this environment), so expect a few small fixes in Xcode. |
| `firmware/` | XIAO ESP32S3 Sense firmware (PlatformIO / Arduino) | **Compiles cleanly.** The audio codec passes a host test. It hasn't run on real hardware yet. |
| `cad/` | Parametric OpenSCAD model + ready STLs | All 6 parts export and fit the P2S bed. Dimensions need checking with calipers. |
| `docs/` | `BLE_PROTOCOL.md` (the contract between app and firmware), `SHOPPING_LIST.md` | |

---

## 1. iPhone test app (works today, no hardware needed)

The app has an **iPhone / Neckband** switch. In iPhone mode it uses the phone's own mic and camera, so you can test the whole experience before the parts arrive:
- Hold 🎙 to talk.
- Hold 👁 to talk *and* attach a photo.
- Claude can also decide on its own to take a photo when your question needs one ("what is this?").
- **Settings → Hardware tests** has three checks: take a photo (can it see?), play back your last recording (can it hear?), and say something (can it speak?).

### What you need
- **A Mac with Xcode.** Apple requires a Mac to build iPhone apps. A free Apple ID works; apps installed that way expire after 7 days and you just re-run them from Xcode. A paid developer account ($99/yr) removes that limit and allows TestFlight.
- **An Anthropic API key** from [platform.claude.com](https://platform.claude.com) → API Keys. Usage is billed per request. Short voice chats cost very little, and photos cost more than text.

### Build steps
```bash
brew install xcodegen
cd ios
xcodegen                       # generates NeckbandAssistant.xcodeproj from project.yml
open NeckbandAssistant.xcodeproj
```
In Xcode: select the **NeckbandAssistant** target → **Signing & Capabilities** → pick your Team (your Apple ID).
If it complains about the bundle ID, change `com.yourname` in `project.yml` and re-run `xcodegen`.
Plug in your iPhone, select it as the run destination, and press ▶. On the phone, enable Developer Mode if asked
(Settings → Privacy & Security → Developer Mode), then trust the developer profile under Settings → General → VPN & Device Management.

When the app opens, paste your API key in Settings.

**Defaults:** model `claude-opus-5-5`, effort **Low** for snappy spoken replies, and server-side fallbacks turned on. If a request is declined by a safety check, the API retries it on a suitable model automatically. You can change the model and effort in Settings.

**Tip:** download a better voice in iOS Settings → Accessibility → Spoken Content → Voices → English → pick an "Enhanced" or "Premium" voice. The app uses the best one installed.

---

## 2. Firmware (when the XIAO arrives)

```bash
pip install platformio          # or install the PlatformIO extension in VS Code
cd firmware
pio run -t upload               # plug the XIAO in over USB-C first
pio device monitor              # watch the log
```
If upload fails: hold the XIAO's **BOOT** button, tap **RESET**, release BOOT, and try again.

**Bench test before any soldering:** power it over USB, open the app, switch to **Neckband**, tap Connect, then run the three hardware tests.
Settings shows the MTU, audio packet drops and photo transfer speed (expect roughly 2–6 s for an 800×600 photo).

**Pins**
- Button: between **D1** and **GND** (no resistor needed; the firmware turns on the internal pull-up).
- Battery: solder the JST cable to the **BAT+ / BAT−** pads on the back of the XIAO.
  **Check polarity with the multimeter before plugging the battery in.** Red should be +.
- Short press = talk on/off, long press (> 0.7 s) = look + ask.
- The orange onboard LED lights whenever the mic is streaming or a photo is being taken, so people around you can see it's on.

---

## 3. CAD (when the printer arrives)

Ready-to-print STLs are in `cad/stl/`. Print in this order:

1. **`size_gauge.stl`** in PLA (~30 min). A thin outline of the band. Put it on and check it clears your neck and the tips land on your collarbones. If not, edit `inner_width` / `inner_depth` in `cad/neckband.scad`.
2. **`camera_pod.stl` + `battery_pod.stl`** in PLA. Check that the real board and battery fit, then adjust the numbers marked **MEASURE**: board size, lens position, USB-C slot.
3. Reprint the pods + lids in **PETG**.
4. **`band.stl`** in **TPU 95A HF**, from the external spool (not the AMS), dried first. Print it flat. The wires snap into the groove on its underside.

To change the design, open `cad/neckband.scad` in [OpenSCAD](https://openscad.org) (free), edit the numbers at the top, then run `cad/tools/export_all.sh` or export from the app.

v0 is boxy on purpose, because it exists to check fit. Once the fit is right, we can make it sleeker: rounder pods, a band that dips down at the collarbones, and maybe splitting the electronics so the camera pod gets much smaller.

---

## Soldering help (YouTube searches)
- "Adafruit Collin's Lab soldering": a clear beginner-to-intermediate refresher
- "how to solder wires to small pads" / "tinning wires": the XIAO battery pads
- "how to solder JST battery connector LiPo safety"
- "heat shrink tubing tutorial"
- "XIAO ESP32S3 battery pads": shows exactly where BAT+/BAT− are

## Safety notes
- LiPo cells: never pierce, crush or short them, and don't leave them charging unattended at first. Always use the protected cells on the list.
- The camera points at other people. Keep the LED visible and be open about it.
