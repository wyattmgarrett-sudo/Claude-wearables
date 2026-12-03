# Clench Control Bands

Two forearm bands read fist clenches (EMG), send small events over Bluetooth to a hub (MacBook now, iPhone later),
which turns them into commands for Claude and speaks the answer through earbuds.
Plan: https://claude.ai/artifact/7XdS1enakTtgdnsUC9CPNy

## What is here
| Folder | What | State |
|---|---|---|
| `firmware/` | Band firmware (XIAO ESP32S3, PlatformIO) and `src/clench_detect.h`, the clench detector | Detector tested on a computer with synthetic signals. Firmware **not compiled**, **not run on hardware** |
| `core/` | `ClenchCore` Swift package: band protocol parsing, left/right/both fusion, command mode state machine, agent adapters (Mock, Claude API, Claude Code CLI, Ollama), and `clench-sim` | **Not compiled** (no Swift in the container it was written in) |
| `sim/clench_logic.py` | Python spec of the fusion + state machine; its tests pass | Tested |
| `cad/` | `band_pod.py` (CadQuery) and exported STLs: v0 boxy test pod, v1 sleek concept, render scene parts | STLs generated; dimensions marked MEASURE are guesses |
| `web/` | `signal-chart.html`: live signal chart in Chrome (Web Bluetooth), calibration buttons, buzz test, CSV recording, demo mode. No install needed | Tested headless with a fake band (`web/test/chart_test.js`); not yet used with a real band |
| `designs/` | Visual design sheets and 3D concept renders | Done |
| `docs/` | `BAND_PROTOCOL.md`, `PARTS_LIST.md`, `WIRING.md` | Done |

## Run what already works (no hardware needed)
```
# detector tests (needs only gcc)
gcc -O2 -Wall -o /tmp/clench_test firmware/test/clench_detect_test.c -lm && /tmp/clench_test
# hub logic spec
python3 sim/clench_logic.py
# live chart demo: open the page, press Demo (no hardware)
(cd web && python3 -m http.server 8000)   # then http://localhost:8000/signal-chart.html in Chrome
# regenerate the casing STLs (pip install cadquery)
cd cad && python3 band_pod.py
```
On the MacBook, once Xcode is installed: `cd core && swift test` then `swift run clench-sim`.

## Not verified yet (be honest with yourself)
- Real EMG will look different from the synthetic test signals; thresholds and timing need tuning on your arms.
- Swift code and band firmware have never been compiled. Expect small fixes on first build.
- Pod and part dimensions are datasheet guesses until you measure the real parts.
