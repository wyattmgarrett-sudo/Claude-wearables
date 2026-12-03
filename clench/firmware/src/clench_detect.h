// clench_detect.h - header-only EMG clench detector (plain C99, no dependencies).
//
// Feed it raw ADC samples at a fixed rate. It removes the DC bias, builds a
// smoothed envelope of the rectified signal, learns the resting noise level,
// and reports groups of 1-3 clenches as a single event shortly after the last
// clench. It runs on the ESP32-S3 and is unit tested on a normal computer
// (see ../test/clench_detect_test.c).
//
// Timing model: time is derived from the sample counter, so the caller must
// push samples at exactly cfg.fs_hz.
#ifndef CLENCH_DETECT_H
#define CLENCH_DETECT_H

#include <math.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  float fs_hz;          // sample rate, e.g. 500
  float dc_tau_ms;      // DC-bias tracker time constant (1000)
  float env_tau_ms;     // envelope smoothing time constant (60)
  float rest_tau_ms;    // resting-level tracker time constant (3000)
  float on_ratio;       // uncalibrated: clench starts above rest * on_ratio (3.0)
  float off_ratio;      // uncalibrated: clench ends below rest * off_ratio (1.8)
  float abs_floor;      // uncalibrated: never trigger below this envelope, in ADC counts (25)
  uint16_t min_ms;      // a clench's envelope must stay above half its peak this long (80); spikes fail

  uint16_t max_ms;      // longer than this is a sustained grip, which is ignored (1200)
  uint16_t gap_ms;      // quiet time required between two clenches (50)
  uint16_t group_ms;    // wait this long after the last clench before reporting (450)
  uint16_t warmup_ms;   // ignore input while the trackers settle (2000)
} ClenchConfig;

typedef struct {
  uint8_t count;        // 1..3 clenches in the group
  uint16_t age_ms;      // ms since the first clench of the group began
  uint16_t peak;        // largest envelope seen in the group (ADC counts)
} ClenchEvent;

typedef struct {
  ClenchConfig cfg;
  float a_dc, a_env, a_rest;
  float dc, env, rest;
  float on_thr, off_thr;
  bool calibrated;
  uint64_t n;           // samples pushed
  bool active, blocked;
  uint32_t act_start_ms, quiet_since_ms, last_end_ms, first_onset_ms;
  uint8_t count;
  float peak;
  uint32_t hi_samples;  // samples spent above half of the burst peak
} ClenchDetector;

static inline ClenchConfig clench_default_config(float fs_hz) {
  ClenchConfig c;
  c.fs_hz = fs_hz;
  c.dc_tau_ms = 1000.0f;
  c.env_tau_ms = 60.0f;
  c.rest_tau_ms = 3000.0f;
  c.on_ratio = 3.0f;
  c.off_ratio = 1.8f;
  c.abs_floor = 25.0f;
  c.min_ms = 80;
  c.max_ms = 1200;
  c.gap_ms = 50;
  c.group_ms = 450;
  c.warmup_ms = 2000;
  return c;
}

static inline float clench__alpha(float tau_ms, float fs_hz) {
  return 1.0f - expf(-1000.0f / (tau_ms * fs_hz));
}

static inline void clench_init(ClenchDetector *d, const ClenchConfig *cfg) {
  d->cfg = *cfg;
  d->a_dc = clench__alpha(cfg->dc_tau_ms, cfg->fs_hz);
  d->a_env = clench__alpha(cfg->env_tau_ms, cfg->fs_hz);
  d->a_rest = clench__alpha(cfg->rest_tau_ms, cfg->fs_hz);
  d->dc = d->env = d->rest = 0.0f;
  d->on_thr = d->off_thr = 0.0f;
  d->calibrated = false;
  d->n = 0;
  d->active = false;
  d->blocked = false;
  d->act_start_ms = d->quiet_since_ms = d->last_end_ms = d->first_onset_ms = 0;
  d->count = 0;
  d->peak = 0.0f;
  d->hi_samples = 0;
}

// Fix the thresholds from a calibration: the resting envelope and the envelope
// of a deliberate LIGHT clench (both in ADC counts). Pass the values the
// detector itself reported through clench_envelope().
static inline void clench_calibrate(ClenchDetector *d, float rest_env, float light_env) {
  float span = light_env - rest_env;
  if (span < 1.0f) span = 1.0f;
  d->on_thr = rest_env + 0.45f * span;
  d->off_thr = rest_env + 0.25f * span;
  d->calibrated = true;
}

static inline void clench_uncalibrate(ClenchDetector *d) { d->calibrated = false; }
static inline float clench_envelope(const ClenchDetector *d) { return d->env; }
static inline float clench_rest(const ClenchDetector *d) { return d->rest; }

// Push one raw ADC sample. Returns true and fills *out when a group of clenches
// is complete.
static inline bool clench_push(ClenchDetector *d, uint16_t adc, ClenchEvent *out) {
  const ClenchConfig *c = &d->cfg;
  float x = (float)adc;
  uint32_t t = (uint32_t)((d->n * 1000ULL) / (uint64_t)c->fs_hz);
  if (d->n == 0) d->dc = x;
  d->n++;

  d->dc += d->a_dc * (x - d->dc);
  float r = fabsf(x - d->dc);
  d->env += d->a_env * (r - d->env);

  if (t < c->warmup_ms) {
    d->rest = d->env;
    d->quiet_since_ms = t;
    return false;
  }

  float on = d->on_thr, off = d->off_thr;
  if (!d->calibrated) {
    on = d->rest * c->on_ratio;
    off = d->rest * c->off_ratio;
    if (on < c->abs_floor) on = c->abs_floor;
    if (off < 0.6f * c->abs_floor) off = 0.6f * c->abs_floor;
  }

  if (!d->active) {
    if (d->env < off) d->blocked = false;
    if (d->env < on) {
      d->rest += d->a_rest * (d->env - d->rest);  // learn the noise floor only while quiet
    } else if (!d->blocked) {
      if (t - d->quiet_since_ms >= c->gap_ms) {
        d->active = true;
        d->act_start_ms = t;
        d->peak = d->env;
        d->hi_samples = 0;
      } else {
        d->blocked = true;  // re-rise too soon after a clench: part of the same burst
      }
    }
  } else {
    if (d->env > d->peak) d->peak = d->env;
    if (d->env > 0.5f * d->peak) d->hi_samples++;
    uint32_t dur = t - d->act_start_ms;
    uint32_t hi_ms = (uint32_t)((d->hi_samples * 1000ULL) / (uint64_t)c->fs_hz);
    if (d->env < off) {
      d->active = false;
      d->quiet_since_ms = t;
      if (hi_ms >= c->min_ms && dur <= c->max_ms) {
        if (d->count == 0) d->first_onset_ms = d->act_start_ms;
        if (d->count < 255) d->count++;
        d->last_end_ms = t;
      }
      // a burst whose envelope is only briefly high (cable bump, twitch) is simply dropped
    } else if (dur > c->max_ms) {
      // sustained grip: not a command. Cancel any group in progress.
      d->active = false;
      d->blocked = true;
      d->count = 0;
      d->quiet_since_ms = t;
    }
  }

  if (!d->active && d->count > 0 && (t - d->last_end_ms) >= c->group_ms) {
    out->count = d->count > 3 ? 3 : d->count;
    out->age_ms = (uint16_t)(t - d->first_onset_ms);
    out->peak = (uint16_t)d->peak;
    d->count = 0;
    return true;
  }
  return false;
}

#ifdef __cplusplus
}
#endif
#endif  // CLENCH_DETECT_H
