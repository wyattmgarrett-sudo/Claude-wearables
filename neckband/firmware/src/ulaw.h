// G.711 µ-law encoder/decoder. Halves the audio bandwidth (16-bit -> 8-bit)
// with quality that is still fine for speech recognition.
#pragma once
#include <stdint.h>

static inline uint8_t linear_to_ulaw(int16_t pcm) {
  const int BIAS = 0x84;
  const int CLIP = 32635;
  int sample = pcm;
  int sign = 0;
  if (sample < 0) {
    sign = 0x80;
    sample = -sample;
  }
  if (sample > CLIP) sample = CLIP;
  sample += BIAS;
  int exponent = 7;
  for (int mask = 0x4000; (sample & mask) == 0 && exponent > 0; exponent--, mask >>= 1) {
  }
  int mantissa = (sample >> (exponent + 3)) & 0x0F;
  return (uint8_t)~(sign | (exponent << 4) | mantissa);
}

static inline int16_t ulaw_to_linear(uint8_t u) {
  u = ~u;
  int sign = u & 0x80;
  int exponent = (u >> 4) & 0x07;
  int mantissa = u & 0x0F;
  int sample = ((mantissa << 3) + 0x84) << exponent;
  sample -= 0x84;
  return (int16_t)(sign ? -sample : sample);
}
