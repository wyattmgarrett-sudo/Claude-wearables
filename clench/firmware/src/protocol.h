// Shared BLE contract for the clench bands. Keep in sync with
// docs/BAND_PROTOCOL.md and core/Sources/ClenchCore/BandProtocol.swift.
#pragma once
#include <stdint.h>

#define BAND_PROTOCOL_VERSION 0
#define FIRMWARE_VERSION 1

#define BAND_SERVICE_UUID "6E7B1001-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define BAND_EVENT_UUID   "6E7B1002-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define BAND_SIGNAL_UUID  "6E7B1003-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define BAND_CONTROL_UUID "6E7B1004-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define BAND_STATUS_UUID  "6E7B1005-4A2C-4D1E-9C3B-2F1A5D8E7C10"

enum : uint8_t { SIDE_LEFT = 0, SIDE_RIGHT = 1 };

// Control opcodes (hub -> band, write)
enum : uint8_t {
  CMD_STREAM       = 0x01,  // [0x01][0|1]            raw signal stream off/on
  CMD_CAL_REST     = 0x02,  // [0x02]                 3 s: learn resting level (arm relaxed)
  CMD_CAL_LIGHT    = 0x03,  // [0x03]                 3 s: learn light-clench level (clench 3x)
  CMD_CAL_CLEAR    = 0x04,  // [0x04]                 back to automatic thresholds
  CMD_BUZZ         = 0x05,  // [0x05][pattern]        see BUZZ_* below
  CMD_LED          = 0x06,  // [0x06][0|1]            debug LED override
  CMD_PING         = 0x07,  // [0x07]                 band replies with a status notify
  CMD_SET_TIMING   = 0x08,  // [0x08][group_ms u16 LE][min_ms u16 LE]
};

enum : uint8_t {
  BUZZ_TICK = 0, BUZZ_ON = 1, BUZZ_OFF = 2, BUZZ_PAUSED = 3, BUZZ_ERROR = 4,
};

// Status flags
enum : uint8_t {
  STATUS_STREAMING  = 0x01,
  STATUS_CALIBRATED = 0x02,
  STATUS_SENSOR_OK  = 0x04,  // signal is not stuck at a rail
  STATUS_CAL_BUSY   = 0x08,
};

// Event packet (band -> hub, notify), 8 bytes:
//   [proto][side][seq u8][count 1..3][age_ms u16 LE][peak u16 LE]
// Signal packet (notify): [seq u16 LE][n u8][flags u8][n x u16 LE samples]
//   flags bit0 = detector is currently inside a clench
// Status (read/notify), 9 bytes:
//   [proto][side][flags][battery% or 0xFF][fw][on_thr u16 LE][rest u16 LE]
#define EVENT_PACKET_LEN 8
#define SIGNAL_SAMPLES_PER_PACKET 20
#define STATUS_PACKET_LEN 9
