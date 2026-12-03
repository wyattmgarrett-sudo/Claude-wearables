# Neckband BLE Protocol (v1)

This is the shared contract between the firmware (`firmware/`) and the iPhone app (`ios/`).
If you change something here, change it in both places:
`firmware/src/protocol.h` and `ios/NeckbandAssistant/NeckbandProtocol.swift`.

## GATT layout

| Name    | UUID                                   | Properties              | Direction      |
|---------|----------------------------------------|-------------------------|----------------|
| Service | `6E7B0001-4A2C-4D1E-9C3B-2F1A5D8E7C10` |                         |                |
| Control | `6E7B0002-4A2C-4D1E-9C3B-2F1A5D8E7C10` | write, write-no-response | phone → device |
| Photo   | `6E7B0003-4A2C-4D1E-9C3B-2F1A5D8E7C10` | notify                  | device → phone |
| Audio   | `6E7B0004-4A2C-4D1E-9C3B-2F1A5D8E7C10` | notify                  | device → phone |
| Status  | `6E7B0005-4A2C-4D1E-9C3B-2F1A5D8E7C10` | read, notify            | device → phone |

The device advertises as **`Neckband`** and includes the service UUID in its advertisement.

## Control commands (first byte = opcode)

| Opcode | Name          | Extra bytes                    | Effect                                  |
|--------|---------------|--------------------------------|-----------------------------------------|
| `0x01` | CAPTURE_PHOTO | 1 byte size (optional, see below) | Take a JPEG and send it on Photo     |
| `0x02` | AUDIO_START   | none                           | Start streaming mic audio on Audio      |
| `0x03` | AUDIO_STOP    | none                           | Stop streaming                          |
| `0x04` | SET_LED       | 1 byte (0 = off, 1 = on)        | Manual LED override (debug)             |
| `0x05` | PING          | none                           | Device answers with a Status notify     |

Photo size codes: `0`=320×240, `1`=640×480, `2`=800×600 (default), `3`=1024×768, `4`=1280×720, `5`=1600×1200.

## Photo packets (notify)

```
byte 0     flags   0x01 = START, 0x02 = END, 0x80 = ERROR
byte 1-2   seq     uint16 little-endian, starts at 0 for each photo
byte 3..   payload
```

- The **START** packet's payload begins with a `uint32` little-endian total JPEG length, followed by the first JPEG bytes.
- A single-packet photo has flags `0x03`.
- **ERROR** packets carry one byte of error code: `1` = camera not ready, `2` = capture failed.
- The app checks that sequence numbers are contiguous and that the final length matches.

## Audio packets (notify)

```
byte 0-1   seq     uint16 little-endian, increments per packet (wraps)
byte 2..   audio   G.711 µ-law, 16 kHz, mono, 8 bits per sample
```

The bandwidth is 16 KB/s. It's compressed enough to fit comfortably over BLE, and plenty for speech recognition.
The app uses gaps in `seq` to count dropped packets.

## Status (read / notify), 4 bytes

```
byte 0  protocol version (1)
byte 1  flags   bit0 = audio streaming, bit1 = camera ok, bit2 = mic ok
byte 2  battery percent (0xFF = unknown; v0 hardware has no battery sense yet)
byte 3  event   0 = none, 1 = button short press (talk toggle), 2 = button long press (look + ask)
```
