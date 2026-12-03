# Band BLE protocol (v0 draft)

Contract between the band firmware and the hub. If you change it, update all three:
`docs/BAND_PROTOCOL.md`, `firmware/src/protocol.h`, `core/Sources/ClenchCore/BandProtocol.swift`.

Each band is a BLE peripheral named `Clench-L` or `Clench-R` that advertises service
`6E7B1001-4A2C-4D1E-9C3B-2F1A5D8E7C10`. The hub connects to both. (The neckband uses `6E7B0001-...`,
so the two projects never collide.) Multi-byte numbers are little endian.

| Characteristic | UUID | Properties | Purpose |
|---|---|---|---|
| Event | `6E7B1002-...` | notify | One packet per finished group of 1-3 clenches |
| Signal | `6E7B1003-...` | notify | Raw samples, only while streaming is on (tuning / live trace) |
| Control | `6E7B1004-...` | write, write-no-response | Hub to band commands |
| Status | `6E7B1005-...` | read, notify | Health and calibration state, every 2 s and on request |

## Event packet (8 bytes)
`[proto=0][side][seq u8][count 1..3][age_ms u16][peak u16]`
- `side`: 0 left, 1 right.
- `age_ms`: milliseconds from the **first** clench of the group to the moment the band sent the packet
  (includes the ~450 ms group wait). The hub computes `first_onset = receive_time - age_ms`, which is how it
  decides whether two bands moved "at the same moment" without synchronising their clocks.
- `peak`: largest envelope in the group, ADC counts. Useful for tuning, ignored by the command logic.

## Signal packet (4 + 2n bytes)
`[seq u16][n u8][flags u8][n x u16 samples]`, n = 20 at 500 Hz, so 25 packets per second (about 1.1 KB/s).
`flags` bit0 = the detector is currently inside a clench. Samples are raw 12-bit ADC counts (about 2048 at rest).
The band drops packets rather than blocking if the radio is busy; use `seq` to see gaps.

## Control opcodes
| Op | Bytes | Meaning |
|---|---|---|
| 0x01 | `[0x01][0\|1]` | Raw stream off / on (LED lights while streaming) |
| 0x02 | `[0x02]` | Calibrate rest: 3 s, arm relaxed |
| 0x03 | `[0x03]` | Calibrate light clench: 3 s, clench lightly three times |
| 0x04 | `[0x04]` | Clear calibration, back to automatic thresholds |
| 0x05 | `[0x05][pattern]` | Buzz: 0 tick, 1 on, 2 off, 3 paused, 4 error |
| 0x06 | `[0x06][0\|1]` | Debug LED override |
| 0x07 | `[0x07]` | Ping; band answers with a Status notify |
| 0x08 | `[0x08][group_ms u16][min_ms u16]` | Tune the group wait and minimum clench width live |

Calibration order: send 0x02, wait 3.5 s, send 0x03, wait 3.5 s. The band then fixes its thresholds.

## Status packet (9 bytes)
`[proto][side][flags][battery%][fw][on_thr u16][rest u16]`
flags: bit0 streaming, bit1 calibrated, bit2 sensor ok, bit3 calibrating. `battery%` is 0xFF (unknown) in v0:
the XIAO has no battery sensing without a resistor divider.

## What the band decides and what the hub decides
- **Band:** finds clenches and counts them (`firmware/src/clench_detect.h`). Knows nothing about left vs right
  combinations, command mode or Claude.
- **Hub:** fuses the two bands into left / right / both gestures (`GestureFusion`), runs command mode, pause and
  confirmation rules (`CommandStateMachine`), then asks the agent.
