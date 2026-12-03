// Shared BLE contract. Keep in sync with docs/BLE_PROTOCOL.md and
// ios/NeckbandAssistant/NeckbandProtocol.swift.
#pragma once
#include <stdint.h>

#define DEVICE_NAME "Neckband"

#define SERVICE_UUID "6E7B0001-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define CONTROL_UUID "6E7B0002-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define PHOTO_UUID   "6E7B0003-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define AUDIO_UUID   "6E7B0004-4A2C-4D1E-9C3B-2F1A5D8E7C10"
#define STATUS_UUID  "6E7B0005-4A2C-4D1E-9C3B-2F1A5D8E7C10"

#define PROTOCOL_VERSION 1

// Control opcodes
enum : uint8_t {
  CMD_CAPTURE_PHOTO = 0x01,
  CMD_AUDIO_START   = 0x02,
  CMD_AUDIO_STOP    = 0x03,
  CMD_SET_LED       = 0x04,
  CMD_PING          = 0x05,
};

// Photo packet flags
enum : uint8_t {
  PHOTO_FLAG_START = 0x01,
  PHOTO_FLAG_END   = 0x02,
  PHOTO_FLAG_ERROR = 0x80,
};

enum : uint8_t {
  PHOTO_ERR_CAMERA_NOT_READY = 1,
  PHOTO_ERR_CAPTURE_FAILED   = 2,
};

// Status flags
enum : uint8_t {
  STATUS_AUDIO_STREAMING = 0x01,
  STATUS_CAMERA_OK       = 0x02,
  STATUS_MIC_OK          = 0x04,
};

// Status events
enum : uint8_t {
  EVENT_NONE        = 0,
  EVENT_BUTTON_SHORT = 1,
  EVENT_BUTTON_LONG  = 2,
};

#define AUDIO_SAMPLE_RATE 16000
