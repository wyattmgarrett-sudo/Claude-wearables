// Host test: gcc -O2 -I../src ulaw_test.c -o /tmp/ulaw_test && /tmp/ulaw_test
#include <stdio.h>
#include <stdlib.h>
#include "ulaw.h"
int main(void) {
  int worst = 0, worst_at = 0;
  for (int x = -32768; x <= 32767; x++) {
    int y = ulaw_to_linear(linear_to_ulaw((int16_t)x));
    int err = abs(y - x);
    int allowed = abs(x) / 16 + 16;  // µ-law error grows with amplitude (~6%)
    if (abs(x) > 32635) allowed = 32768 - 32124 + 200;  // clipped region
    if (err > allowed) { printf("FAIL x=%d y=%d\n", x, y); return 1; }
    if (err > worst) { worst = err; worst_at = x; }
  }
  // all 256 codes must decode/encode stably
  for (int c = 0; c < 256; c++) {
    int16_t v = ulaw_to_linear((uint8_t)c);
    if (ulaw_to_linear(linear_to_ulaw(v)) != v) { printf("FAIL code %d\n", c); return 1; }
  }
  printf("PASS: all 65536 inputs within tolerance (max err %d at %d); 256 codes stable\n", worst, worst_at);
  return 0;
}
