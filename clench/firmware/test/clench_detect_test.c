// Host test for clench_detect.h. Build and run:
//   gcc -O2 -Wall -o /tmp/clench_test firmware/test/clench_detect_test.c -lm && /tmp/clench_test
// Generates synthetic EMG (noise bursts around a DC bias) and checks detection rates.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../src/clench_detect.h"

#define FS 500
static uint32_t rng = 12345;
static float urand(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return (rng & 0xFFFFFF) / 16777216.0f; }
static float gauss(void) { return (urand() + urand() + urand() + urand() - 2.0f) * 1.7320508f; }

typedef struct { float *s; int n, cap; } Sig;
static void sig_init(Sig *g, int seconds) { g->cap = seconds * FS; g->s = calloc(g->cap, sizeof(float)); g->n = 0; }
// append `ms` of signal: noise sigma `base` plus an optional burst of sigma `amp`
static void add(Sig *g, int ms, float base, float amp, int attack, int release) {
  int len = ms * FS / 1000;
  for (int i = 0; i < len && g->n < g->cap; i++) {
    float shape = 1.0f;
    int a = attack * FS / 1000, r = release * FS / 1000;
    if (a > 0 && i < a) shape = (float)i / a;
    if (r > 0 && i > len - r) shape = (float)(len - i) / r;
    g->s[g->n++] = 2048.0f + gauss() * (base + amp * shape);
  }
}
static void quiet(Sig *g, int ms, float base) { add(g, ms, base, 0, 0, 0); }
static void clench(Sig *g, int ms, float base, float amp) { add(g, ms, base, amp, 20, 40); }

static int run(const Sig *g, ClenchDetector *d, int *counts /*[4]*/, int *events_total) {
  ClenchEvent e; int total = 0;
  for (int i = 0; i < g->n; i++) {
    float v = g->s[i]; if (v < 0) v = 0; if (v > 4095) v = 4095;
    if (clench_push(d, (uint16_t)v, &e)) { counts[e.count]++; total++; }
  }
  *events_total = total;
  return total;
}

static int fails = 0;
#define CHECK(cond, ...) do { if (!(cond)) { printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); fails++; } } while (0)

int main(void) {
  const float base = 4.0f;       // resting noise sigma (ADC counts)
  const float strong = 150.0f;   // hard clench sigma
  const float light = 60.0f;     // light clench sigma

  // 1) 20 single, 20 double (200 ms gap), 20 triple, strong clenches, uncalibrated.
  {
    Sig g; sig_init(&g, 400); ClenchDetector d; ClenchConfig c = clench_default_config(FS); clench_init(&d, &c);
    quiet(&g, 3000, base);
    for (int i = 0; i < 20; i++) { clench(&g, 280, base, strong); quiet(&g, 2000, base); }
    for (int i = 0; i < 20; i++) { for (int k = 0; k < 2; k++) { clench(&g, 250, base, strong); quiet(&g, 200, base); } quiet(&g, 2000, base); }
    for (int i = 0; i < 20; i++) { for (int k = 0; k < 3; k++) { clench(&g, 250, base, strong); quiet(&g, 200, base); } quiet(&g, 2000, base); }
    int counts[4] = {0}, total; run(&g, &d, counts, &total);
    printf("strong, uncalibrated: single=%d double=%d triple=%d (expect 20/20/20)\n", counts[1], counts[2], counts[3]);
    CHECK(counts[1] >= 19 && counts[1] <= 20, "single count %d", counts[1]);
    CHECK(counts[2] >= 19 && counts[2] <= 21, "double count %d", counts[2]);
    CHECK(counts[3] >= 19 && counts[3] <= 21, "triple count %d", counts[3]);
    CHECK(total <= 62, "too many events %d", total);
    free(g.s);
  }

  // 2) 20 deliberate double LIGHT clenches with calibrated thresholds (the milestone).
  {
    Sig g; sig_init(&g, 120); ClenchDetector d; ClenchConfig c = clench_default_config(FS); clench_init(&d, &c);
    quiet(&g, 3000, base);
    for (int i = 0; i < 20; i++) { for (int k = 0; k < 2; k++) { clench(&g, 220, base, light); quiet(&g, 220, base); } quiet(&g, 1800, base); }
    clench_calibrate(&d, 3.2f, 0.8f * light);  // rest envelope, light-clench envelope
    int counts[4] = {0}, total; run(&g, &d, counts, &total);
    printf("light, calibrated: double=%d of 20, other events=%d\n", counts[2], total - counts[2]);
    CHECK(counts[2] >= 19, "double detections %d of 20", counts[2]);
    CHECK(total - counts[2] <= 1, "wrong-count events %d", total - counts[2]);
    free(g.s);
  }

  // 3) five minutes of normal movement: noise, small chatter, cable-bump spikes, sustained grips.
  {
    Sig g; sig_init(&g, 310); ClenchDetector d; ClenchConfig c = clench_default_config(FS); clench_init(&d, &c);
    quiet(&g, 3000, base);
    clench_calibrate(&d, 3.2f, 0.8f * light);
    for (int s = 0; s < 150; s++) {
      int r = (int)(urand() * 6);
      if (r == 0) add(&g, 400, base, 18.0f, 50, 50);        // gesturing chatter, well under a clench
      else if (r == 1) add(&g, 20, base, 600.0f, 0, 0);     // 20 ms cable bump
      else if (r == 2) add(&g, 2500, base, 120.0f, 30, 60); // sustained grip, 2.5 s
      else quiet(&g, 400, base);
      quiet(&g, 1500, base);
    }
    int counts[4] = {0}, total; run(&g, &d, counts, &total);
    printf("5 min movement test: false triggers=%d (expect 0)\n", total);
    CHECK(total == 0, "false triggers %d", total);
    free(g.s);
  }

  // 4) sample-rate / time sanity: event age spans roughly the clench sequence.
  {
    Sig g; sig_init(&g, 20); ClenchDetector d; ClenchConfig c = clench_default_config(FS); clench_init(&d, &c);
    quiet(&g, 3000, base);
    clench(&g, 250, base, strong); quiet(&g, 200, base); clench(&g, 250, base, strong); quiet(&g, 2000, base);
    ClenchEvent e; int got = 0;
    for (int i = 0; i < g.n; i++) if (clench_push(&d, (uint16_t)g.s[i], &e)) { got = 1; break; }
    CHECK(got && e.count == 2, "expected one double event");
    // first onset to report = 250 + 200 + 250 + group 450 = ~1150 ms
    CHECK(got && e.age_ms > 1000 && e.age_ms < 1350, "age_ms %d", got ? e.age_ms : -1);
    printf("age_ms for a double = %d (expect about 1150-1300)\n", got ? e.age_ms : -1);
    free(g.s);
  }

  printf(fails ? "RESULT: %d FAILED\n" : "RESULT: all passed\n", fails);
  return fails ? 1 : 0;
}
