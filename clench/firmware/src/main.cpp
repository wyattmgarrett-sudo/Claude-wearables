// Clench band firmware v0.1 - Seeed XIAO ESP32S3 + BioAmp EMG sensor.
// STATUS: written but not yet compiled or run on hardware.
//
// Wiring (bench defaults, change the pins below if you wire differently):
//   BioAmp OUT -> A0 (GPIO1)     BioAmp VCC -> 3V3     BioAmp GND -> GND
//   Vibration motor (optional) -> D2 via a transistor + flyback diode
//   Battery on the XIAO BAT pads through a physical slide switch.
//
// Flow: a 500 Hz sampling task feeds clench_detect.h. Each finished group of
// clenches becomes one BLE Event notification. The hub does the left/right/both
// logic and the command map; this firmware only reports what it felt.
#include <Arduino.h>
#include <NimBLEDevice.h>
#include <algorithm>
#include <vector>

#include "clench_detect.h"
#include "protocol.h"

#ifndef BAND_SIDE
#define BAND_SIDE SIDE_LEFT
#endif
#if BAND_SIDE == 0
#define DEVICE_NAME "Clench-L"
#else
#define DEVICE_NAME "Clench-R"
#endif

static const int SENSOR_PIN = A0;
static const int BUZZ_PIN = D2;
static const int LED_PIN = LED_BUILTIN;  // active LOW on the XIAO
static const float FS_HZ = 500.0f;

static NimBLEServer* server = nullptr;
static NimBLECharacteristic *eventChr, *signalChr, *statusChr;
static volatile bool bleConnected = false;
static volatile bool streaming = false;
static volatile int ledOverride = -1;

static ClenchDetector det;
static portMUX_TYPE detMux = portMUX_INITIALIZER_UNLOCKED;
static uint8_t eventSeq = 0;
static uint16_t signalSeq = 0;

// Events produced by the sampling task, consumed by loop().
static QueueHandle_t eventQueue;

// Calibration state (sampling task owns it)
enum CalMode : uint8_t { CAL_NONE, CAL_REST, CAL_LIGHT };
static volatile CalMode calMode = CAL_NONE;
static std::vector<float> calEnv;
static float calRestEnv = 3.0f;
static volatile bool calibrated = false;

// Buzz request (pattern + 1, 0 = none)
static volatile uint8_t buzzRequest = 0;

static void sendStatus(bool notifyNow) {
  uint8_t s[STATUS_PACKET_LEN];
  uint8_t flags = 0;
  if (streaming) flags |= STATUS_STREAMING;
  if (calibrated) flags |= STATUS_CALIBRATED;
  if (calMode != CAL_NONE) flags |= STATUS_CAL_BUSY;
  float env = clench_envelope(&det);
  if (env > 0.0f || millis() < 3000) flags |= STATUS_SENSOR_OK;  // refined in v1
  uint16_t on = (uint16_t)det.on_thr, rest = (uint16_t)clench_rest(&det);
  s[0] = BAND_PROTOCOL_VERSION; s[1] = BAND_SIDE; s[2] = flags; s[3] = 0xFF /* battery unknown in v0 */;
  s[4] = FIRMWARE_VERSION; s[5] = on & 0xFF; s[6] = on >> 8; s[7] = rest & 0xFF; s[8] = rest >> 8;
  statusChr->setValue(s, sizeof(s));
  if (notifyNow && bleConnected) statusChr->notify();
}

// ---- buzz patterns (ms on / off pairs, 0 terminates) ----
static void runBuzz(uint8_t pattern) {
  static const uint16_t P[5][7] = {
      {25, 0, 0, 0, 0, 0, 0},                    // tick
      {80, 60, 80, 0, 0, 0, 0},                  // on: two short
      {200, 0, 0, 0, 0, 0, 0},                   // off: one long
      {40, 40, 40, 40, 40, 0, 0},                // paused: three tiny
      {300, 100, 300, 0, 0, 0, 0}};              // error
  if (pattern > BUZZ_ERROR) return;
  for (int i = 0; i < 7 && P[pattern][i]; i += 2) {
    digitalWrite(BUZZ_PIN, HIGH);
    vTaskDelay(pdMS_TO_TICKS(P[pattern][i]));
    digitalWrite(BUZZ_PIN, LOW);
    if (i + 1 < 7 && P[pattern][i + 1]) vTaskDelay(pdMS_TO_TICKS(P[pattern][i + 1]));
  }
}

// ---- sampling task: 500 Hz, core 1 ----
static void samplingTask(void*) {
  TickType_t last = xTaskGetTickCount();
  uint16_t block[SIGNAL_SAMPLES_PER_PACKET];
  int blockN = 0;
  uint32_t calSamples = 0;
  for (;;) {
    // Arduino-ESP32 ticks at 1 kHz, so we sample every 2 ticks = 500 Hz.
    vTaskDelayUntil(&last, pdMS_TO_TICKS(2));
    uint32_t acc = 0;
    for (int i = 0; i < 4; i++) acc += analogRead(SENSOR_PIN);  // light oversampling
    uint16_t adc = (uint16_t)(acc / 4);

    ClenchEvent ev;
    bool got;
    portENTER_CRITICAL(&detMux);
    got = clench_push(&det, adc, &ev);
    float env = clench_envelope(&det);
    bool active = det.active;
    portEXIT_CRITICAL(&detMux);

    if (got) xQueueSend(eventQueue, &ev, 0);

    // Calibration windows: 3 s each.
    if (calMode != CAL_NONE) {
      calEnv.push_back(env);
      if (++calSamples >= (uint32_t)(3.0f * FS_HZ)) {
        std::vector<float> v = calEnv;
        calEnv.clear();
        calSamples = 0;
        if (calMode == CAL_REST) {
          float sum = 0; for (float e : v) sum += e;
          calRestEnv = sum / v.size();
        } else {
          // light clench level = mean of the top 20% of envelope samples
          std::sort(v.begin(), v.end());
          size_t from = v.size() * 8 / 10; float sum = 0;
          for (size_t i = from; i < v.size(); i++) sum += v[i];
          float lightEnv = sum / (v.size() - from);
          portENTER_CRITICAL(&detMux);
          clench_calibrate(&det, calRestEnv, lightEnv);
          portEXIT_CRITICAL(&detMux);
          calibrated = true;
        }
        calMode = CAL_NONE;
      }
    } else {
      calSamples = 0;
    }

    if (streaming && bleConnected) {
      block[blockN++] = adc;
      if (blockN == SIGNAL_SAMPLES_PER_PACKET) {
        uint8_t pkt[4 + 2 * SIGNAL_SAMPLES_PER_PACKET];
        pkt[0] = signalSeq & 0xFF; pkt[1] = signalSeq >> 8; signalSeq++;
        pkt[2] = SIGNAL_SAMPLES_PER_PACKET; pkt[3] = active ? 1 : 0;
        for (int i = 0; i < SIGNAL_SAMPLES_PER_PACKET; i++) { pkt[4 + 2 * i] = block[i] & 0xFF; pkt[5 + 2 * i] = block[i] >> 8; }
        signalChr->notify(pkt, sizeof(pkt));  // real-time: if the stack is full, drop
        blockN = 0;
      }
    } else {
      blockN = 0;
    }

  }
}

// ---- BLE ----
class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* s, NimBLEConnInfo& info) override {
    bleConnected = true;
    s->updateConnParams(info.getConnHandle(), 12, 24, 0, 400);  // 15-30 ms interval
    Serial.println("[ble] connected");
  }
  void onDisconnect(NimBLEServer* s, NimBLEConnInfo& info, int reason) override {
    bleConnected = false;
    streaming = false;
    Serial.printf("[ble] disconnected (%d), advertising again\n", reason);
    NimBLEDevice::startAdvertising();
  }
};

class ControlCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo& info) override {
    NimBLEAttValue v = c->getValue();
    if (v.length() < 1) return;
    const uint8_t* d = v.data();
    switch (d[0]) {
      case CMD_STREAM: streaming = v.length() >= 2 && d[1]; sendStatus(true); break;
      case CMD_CAL_REST: calEnv.clear(); calMode = CAL_REST; break;
      case CMD_CAL_LIGHT: calEnv.clear(); calMode = CAL_LIGHT; break;
      case CMD_CAL_CLEAR:
        portENTER_CRITICAL(&detMux); clench_uncalibrate(&det); portEXIT_CRITICAL(&detMux);
        calibrated = false; sendStatus(true); break;
      case CMD_BUZZ: if (v.length() >= 2) buzzRequest = d[1] + 1; break;
      case CMD_LED: ledOverride = (v.length() >= 2) ? d[1] : -1; break;
      case CMD_PING: sendStatus(true); break;
      case CMD_SET_TIMING:
        if (v.length() >= 5) {
          portENTER_CRITICAL(&detMux);
          det.cfg.group_ms = d[1] | (d[2] << 8);
          det.cfg.min_ms = d[3] | (d[4] << 8);
          portEXIT_CRITICAL(&detMux);
        }
        break;
    }
  }
};

void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\nClench band firmware v0.1 (" DEVICE_NAME ")");

  pinMode(LED_PIN, OUTPUT); digitalWrite(LED_PIN, HIGH);
  pinMode(BUZZ_PIN, OUTPUT); digitalWrite(BUZZ_PIN, LOW);
  analogReadResolution(12);

  ClenchConfig cfg = clench_default_config(FS_HZ);
  clench_init(&det, &cfg);
  eventQueue = xQueueCreate(8, sizeof(ClenchEvent));

  NimBLEDevice::init(DEVICE_NAME);
  server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService* svc = server->createService(BAND_SERVICE_UUID);
  eventChr = svc->createCharacteristic(BAND_EVENT_UUID, NIMBLE_PROPERTY::NOTIFY);
  signalChr = svc->createCharacteristic(BAND_SIGNAL_UUID, NIMBLE_PROPERTY::NOTIFY);
  NimBLECharacteristic* ctl =
      svc->createCharacteristic(BAND_CONTROL_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  ctl->setCallbacks(new ControlCallbacks());
  statusChr = svc->createCharacteristic(BAND_STATUS_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);
  sendStatus(false);

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(BAND_SERVICE_UUID);
  adv->setName(DEVICE_NAME);
  adv->enableScanResponse(true);
  adv->start();
  Serial.println("[ble] advertising as " DEVICE_NAME);

  xTaskCreatePinnedToCore(samplingTask, "sample", 6144, nullptr, 6, nullptr, 1);
}

void loop() {
  // Buzz patterns run here, not in the sampling task, so they never stall sampling.
  uint8_t b = buzzRequest;
  if (b) { buzzRequest = 0; runBuzz(b - 1); }
  ClenchEvent ev;
  while (xQueueReceive(eventQueue, &ev, 0) == pdTRUE) {
    uint8_t p[EVENT_PACKET_LEN] = {BAND_PROTOCOL_VERSION, BAND_SIDE, eventSeq++, ev.count,
                                   (uint8_t)(ev.age_ms & 0xFF), (uint8_t)(ev.age_ms >> 8),
                                   (uint8_t)(ev.peak & 0xFF), (uint8_t)(ev.peak >> 8)};
    Serial.printf("[clench] %s x%u (age %u ms, peak %u)\n", DEVICE_NAME, ev.count, ev.age_ms, ev.peak);
    if (bleConnected) { eventChr->setValue(p, sizeof(p)); eventChr->notify(); }
  }
  // LED: on while a BLE client is streaming the signal (privacy-style indicator), or by override.
  bool led = ledOverride >= 0 ? ledOverride == 1 : (streaming && bleConnected);
  digitalWrite(LED_PIN, led ? LOW : HIGH);
  static uint32_t lastStatus = 0;
  if (millis() - lastStatus > 2000) { lastStatus = millis(); sendStatus(true); }
  delay(5);
}
