// Neckband v0 firmware: Seeed XIAO ESP32S3 Sense
//
// What it does:
//   * Advertises over BLE as "Neckband" (see docs/BLE_PROTOCOL.md)
//   * On request, takes a JPEG photo and streams it to the phone in chunks
//   * On request, streams the onboard PDM mic as 16 kHz µ-law audio
//   * Optional button on D1 (to GND): short press = talk toggle, long press = look + ask
//   * The onboard LED lights while the mic is streaming or a photo is being taken
//     (a visible "recording" indicator is a must for a wearable camera)

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <ESP_I2S.h>
#include "esp_camera.h"

#include "camera_pins.h"
#include "protocol.h"
#include "ulaw.h"

// ---------------- Config ----------------
static const int BUTTON_PIN = D1;          // optional momentary button to GND
static const int LED_PIN = LED_BUILTIN;    // GPIO21 on XIAO ESP32S3, active LOW
static const int MIC_GAIN = 4;             // software gain; PDM mic is quiet. Lower if audio clips.
static const uint32_t LONG_PRESS_MS = 700;
static const uint16_t MAX_NOTIFY_PAYLOAD = 244;  // cap even if MTU is larger

// ---------------- State ----------------
static NimBLEServer* server = nullptr;
static NimBLECharacteristic* photoChr = nullptr;
static NimBLECharacteristic* audioChr = nullptr;
static NimBLECharacteristic* statusChr = nullptr;

static volatile bool bleConnected = false;
static volatile uint16_t peerMtu = 23;
static volatile bool audioStreaming = false;
static volatile bool photoRequested = false;
static volatile uint8_t photoSizeCode = 2;
static volatile int ledOverride = -1;  // -1 = automatic
static volatile bool photoInProgress = false;

static bool cameraOk = false;
static bool micOk = false;
static I2SClass i2s;

// ---------------- Helpers ----------------
static uint16_t notifyPayloadSize() {
  // ATT notification payload = MTU - 3
  uint16_t p = peerMtu > 3 ? peerMtu - 3 : 20;
  return p > MAX_NOTIFY_PAYLOAD ? MAX_NOTIFY_PAYLOAD : p;
}

// Notify with retry: when the BLE stack's buffers are full, notify() fails;
// back off briefly and try again instead of dropping data.
static bool sendNotify(NimBLECharacteristic* chr, const uint8_t* data, size_t len) {
  for (int attempt = 0; attempt < 300; attempt++) {
    if (!bleConnected) return false;
    if (chr->notify(data, len)) return true;
    delay(3);
  }
  return false;
}

static void pushStatus(uint8_t event) {
  if (!statusChr) return;
  uint8_t flags = 0;
  if (audioStreaming) flags |= STATUS_AUDIO_STREAMING;
  if (cameraOk) flags |= STATUS_CAMERA_OK;
  if (micOk) flags |= STATUS_MIC_OK;
  uint8_t value[4] = {PROTOCOL_VERSION, flags, 0xFF /* battery unknown */, event};
  statusChr->setValue(value, sizeof(value));
  if (bleConnected) statusChr->notify();
  // Keep the readable value free of one-shot events
  value[3] = EVENT_NONE;
  statusChr->setValue(value, sizeof(value));
}

static void updateLed() {
  bool on;
  if (ledOverride >= 0) on = ledOverride == 1;
  else on = audioStreaming || photoInProgress;
  digitalWrite(LED_PIN, on ? LOW : HIGH);  // active LOW
}

static framesize_t frameSizeFor(uint8_t code) {
  switch (code) {
    case 0: return FRAMESIZE_QVGA;
    case 1: return FRAMESIZE_VGA;
    case 2: return FRAMESIZE_SVGA;
    case 3: return FRAMESIZE_XGA;
    case 4: return FRAMESIZE_HD;
    case 5: return FRAMESIZE_UXGA;
    default: return FRAMESIZE_SVGA;
  }
}

// ---------------- BLE callbacks ----------------
class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* s, NimBLEConnInfo& info) override {
    bleConnected = true;
    // Ask for a short connection interval (12-24 x 1.25 ms) for throughput.
    s->updateConnParams(info.getConnHandle(), 12, 24, 0, 400);
    Serial.println("[ble] connected");
  }
  void onDisconnect(NimBLEServer* s, NimBLEConnInfo& info, int reason) override {
    bleConnected = false;
    audioStreaming = false;
    peerMtu = 23;
    Serial.printf("[ble] disconnected (reason %d), advertising again\n", reason);
    NimBLEDevice::startAdvertising();
  }
  void onMTUChange(uint16_t mtu, NimBLEConnInfo& info) override {
    peerMtu = mtu;
    Serial.printf("[ble] MTU = %u\n", mtu);
  }
};

class ControlCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo& info) override {
    NimBLEAttValue v = c->getValue();
    if (v.length() < 1) return;
    const uint8_t* d = v.data();
    switch (d[0]) {
      case CMD_CAPTURE_PHOTO:
        photoSizeCode = v.length() >= 2 ? d[1] : 2;
        photoRequested = true;
        break;
      case CMD_AUDIO_START:
        audioStreaming = micOk;
        pushStatus(EVENT_NONE);
        break;
      case CMD_AUDIO_STOP:
        audioStreaming = false;
        pushStatus(EVENT_NONE);
        break;
      case CMD_SET_LED:
        ledOverride = v.length() >= 2 ? (d[1] ? 1 : 0) : -1;
        break;
      case CMD_PING:
        pushStatus(EVENT_NONE);
        break;
      default:
        Serial.printf("[ble] unknown opcode 0x%02x\n", d[0]);
    }
    updateLed();
  }
};

// ---------------- Camera ----------------
static bool initCamera() {
  camera_config_t config = {};
  config.ledc_channel = LEDC_CHANNEL_0;
  config.ledc_timer = LEDC_TIMER_0;
  config.pin_d0 = Y2_GPIO_NUM;
  config.pin_d1 = Y3_GPIO_NUM;
  config.pin_d2 = Y4_GPIO_NUM;
  config.pin_d3 = Y5_GPIO_NUM;
  config.pin_d4 = Y6_GPIO_NUM;
  config.pin_d5 = Y7_GPIO_NUM;
  config.pin_d6 = Y8_GPIO_NUM;
  config.pin_d7 = Y9_GPIO_NUM;
  config.pin_xclk = XCLK_GPIO_NUM;
  config.pin_pclk = PCLK_GPIO_NUM;
  config.pin_vsync = VSYNC_GPIO_NUM;
  config.pin_href = HREF_GPIO_NUM;
  config.pin_sccb_sda = SIOD_GPIO_NUM;
  config.pin_sccb_scl = SIOC_GPIO_NUM;
  config.pin_pwdn = PWDN_GPIO_NUM;
  config.pin_reset = RESET_GPIO_NUM;
  config.xclk_freq_hz = 20000000;
  config.pixel_format = PIXFORMAT_JPEG;
  config.frame_size = FRAMESIZE_SVGA;
  config.jpeg_quality = 12;  // 0-63, lower = better quality / bigger file
  config.fb_count = 2;
  config.fb_location = CAMERA_FB_IN_PSRAM;
  config.grab_mode = CAMERA_GRAB_LATEST;

  esp_err_t err = esp_camera_init(&config);
  if (err != ESP_OK) {
    Serial.printf("[cam] init failed: 0x%x\n", err);
    return false;
  }
  sensor_t* s = esp_camera_sensor_get();
  Serial.printf("[cam] ready, sensor PID 0x%x\n", s ? s->id.PID : 0);
  return true;
}

static void sendPhotoError(uint8_t code) {
  uint8_t pkt[4] = {PHOTO_FLAG_ERROR, 0, 0, code};
  sendNotify(photoChr, pkt, sizeof(pkt));
}

static void captureAndSendPhoto(uint8_t sizeCode) {
  if (!cameraOk) {
    sendPhotoError(PHOTO_ERR_CAMERA_NOT_READY);
    return;
  }
  photoInProgress = true;
  updateLed();

  sensor_t* s = esp_camera_sensor_get();
  framesize_t wanted = frameSizeFor(sizeCode);
  if (s && s->status.framesize != wanted) {
    s->set_framesize(s, wanted);
    delay(50);
  }
  // Throw away a frame so we send a fresh one, not one buffered earlier.
  camera_fb_t* fb = esp_camera_fb_get();
  if (fb) esp_camera_fb_return(fb);
  fb = esp_camera_fb_get();

  if (!fb) {
    Serial.println("[cam] capture failed");
    sendPhotoError(PHOTO_ERR_CAPTURE_FAILED);
    photoInProgress = false;
    updateLed();
    return;
  }

  uint32_t t0 = millis();
  const uint16_t payload = notifyPayloadSize() - 3;  // 3-byte header
  uint8_t pkt[MAX_NOTIFY_PAYLOAD];
  size_t sent = 0;
  uint16_t seq = 0;
  bool ok = true;

  while (ok && (sent < fb->len || seq == 0)) {
    uint8_t flags = 0;
    size_t off = 3;
    if (seq == 0) {
      flags |= PHOTO_FLAG_START;
      uint32_t total = fb->len;
      memcpy(pkt + off, &total, 4);  // ESP32 is little-endian
      off += 4;
    }
    size_t room = payload + 3 - off;
    size_t n = fb->len - sent < room ? fb->len - sent : room;
    memcpy(pkt + off, fb->buf + sent, n);
    sent += n;
    if (sent >= fb->len) flags |= PHOTO_FLAG_END;
    pkt[0] = flags;
    pkt[1] = seq & 0xFF;
    pkt[2] = seq >> 8;
    ok = sendNotify(photoChr, pkt, off + n);
    seq++;
  }

  Serial.printf("[cam] sent %u bytes in %u packets, %lu ms (%s)\n", (unsigned)fb->len, seq,
                (unsigned long)(millis() - t0), ok ? "ok" : "FAILED");
  esp_camera_fb_return(fb);
  photoInProgress = false;
  updateLed();
}

// ---------------- Microphone ----------------
static bool initMic() {
  i2s.setPinsPdmRx(MIC_PDM_CLK_PIN, MIC_PDM_DATA_PIN);
  if (!i2s.begin(I2S_MODE_PDM_RX, AUDIO_SAMPLE_RATE, I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_MONO)) {
    Serial.println("[mic] I2S PDM init failed");
    return false;
  }
  Serial.println("[mic] ready");
  return true;
}

// Runs forever on its own task: reads the mic and, while streaming, packs
// µ-law samples into BLE notifications.
static void audioTask(void*) {
  const size_t SAMPLES = 320;  // 20 ms at 16 kHz
  static int16_t samples[SAMPLES];
  static uint8_t pkt[MAX_NOTIFY_PAYLOAD];
  size_t fill = 2;  // bytes 0-1 are the sequence number
  uint16_t seq = 0;

  for (;;) {
    size_t got = i2s.readBytes((char*)samples, sizeof(samples));
    if (!audioStreaming || !bleConnected) {
      fill = 2;
      if (got == 0) vTaskDelay(pdMS_TO_TICKS(10));
      continue;
    }
    size_t count = got / sizeof(int16_t);
    const size_t packetSize = notifyPayloadSize();
    for (size_t i = 0; i < count; i++) {
      int32_t v = (int32_t)samples[i] * MIC_GAIN;
      if (v > 32767) v = 32767;
      if (v < -32768) v = -32768;
      pkt[fill++] = linear_to_ulaw((int16_t)v);
      if (fill >= packetSize) {
        pkt[0] = seq & 0xFF;
        pkt[1] = seq >> 8;
        // Audio is real-time: one quick try, then drop (the app counts gaps).
        if (!audioChr->notify(pkt, fill)) {
          delay(2);
          audioChr->notify(pkt, fill);
        }
        seq++;
        fill = 2;
      }
    }
  }
}

// ---------------- Button ----------------
static void pollButton() {
  static bool lastDown = false;
  static uint32_t downAt = 0;
  bool down = digitalRead(BUTTON_PIN) == LOW;
  uint32_t now = millis();
  if (down && !lastDown) downAt = now;
  if (!down && lastDown) {
    uint32_t held = now - downAt;
    if (held > 30) {  // debounce
      uint8_t ev = held >= LONG_PRESS_MS ? EVENT_BUTTON_LONG : EVENT_BUTTON_SHORT;
      Serial.printf("[btn] %s press\n", ev == EVENT_BUTTON_LONG ? "long" : "short");
      pushStatus(ev);
    }
  }
  lastDown = down;
}

// ---------------- Setup / loop ----------------
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\nNeckband firmware v0.1");

  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
  pinMode(BUTTON_PIN, INPUT_PULLUP);

  cameraOk = initCamera();
  micOk = initMic();

  NimBLEDevice::init(DEVICE_NAME);
  NimBLEDevice::setMTU(247);

  server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());

  NimBLEService* svc = server->createService(SERVICE_UUID);
  NimBLECharacteristic* controlChr =
      svc->createCharacteristic(CONTROL_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  controlChr->setCallbacks(new ControlCallbacks());
  photoChr = svc->createCharacteristic(PHOTO_UUID, NIMBLE_PROPERTY::NOTIFY);
  audioChr = svc->createCharacteristic(AUDIO_UUID, NIMBLE_PROPERTY::NOTIFY);
  statusChr = svc->createCharacteristic(STATUS_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);
  // (services start automatically with the server in NimBLE 2.x)
  pushStatus(EVENT_NONE);

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setName(DEVICE_NAME);
  adv->enableScanResponse(true);
  adv->start();
  Serial.println("[ble] advertising as " DEVICE_NAME);

  if (micOk) {
    // Core 1; the BLE host runs on core 0.
    xTaskCreatePinnedToCore(audioTask, "audio", 8192, nullptr, 5, nullptr, 1);
  }
}

void loop() {
  pollButton();
  if (photoRequested) {
    photoRequested = false;
    captureAndSendPhoto(photoSizeCode);
  }
  delay(5);
}
