// Brings the harbor illustration to life: the sea ripples and glints, the
// clouds billow, the banners wave and the ships ride the swell. Every motion
// repeats a whole number of times in LOOP seconds, so the scene loops forever
// without a seam. The mask says where each effect may act: red is water,
// green is cloud, blue is cloth and ships. A pixel beside a banner moves
// only when the cloth swings over it, so the cliff and cloud behind stay put.
#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uOrigin;  // where the image's top left is drawn, in local pixels
uniform vec2 uDrawn;   // the image's drawn size, in local pixels
uniform float uTime;   // seconds into the loop, 0 to LOOP
uniform sampler2D uImage;
uniform sampler2D uMask;

out vec4 fragColor;

const float TAU = 6.28318530718;
const float LOOP = 24.0;
const vec2 IMG = vec2(1983.0, 793.0);

// A phase that turns `cycles` whole times per loop.
float turn(float cycles) { return TAU * cycles * uTime / LOOP; }

// A pseudo-random number from 0 to 1 for a cell (Dave Hoskins' hash12).
float hash(vec2 q) {
  vec3 p3 = fract(vec3(q.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

// A soft 0 to 1 window over [lo, hi], fading in and out over `edge` pixels.
float window(float v, float lo, float hi, float edge) {
  return smoothstep(lo - edge, lo, v) * (1.0 - smoothstep(hi, hi + edge, v));
}

// A banner on a pole at (pole, top), `len` long and `h` high, waving in the
// wind by up to `amp` pixels: still at the pole, freest at the tip.
float banner(vec2 p, float pole, float top, float len, float h, float amp, float cycles) {
  float box = window(p.x, pole, pole + len + 6.0, 4.0) * window(p.y, top - 6.0, top + h + 6.0, 6.0);
  if (box <= 0.0) return 0.0;
  float free = clamp((p.x - pole) / len, 0.0, 1.0);
  return box * free * amp * sin((p.x - pole) * 0.11 - turn(cycles));
}

// A ship in the box from (x0, y0) to (x1, y1) rising, falling and rolling.
vec2 ship(vec2 p, float x0, float y0, float x1, float y1, float lift, float cycles, float phase) {
  float box = window(p.x, x0, x1, 10.0) * window(p.y, y0, y1, 10.0);
  if (box <= 0.0) return vec2(0.0);
  float rise = lift * sin(turn(cycles) + phase);
  float roll = 0.006 * sin(turn(cycles) + phase + 1.3) * (p.x - (x0 + x1) * 0.5);
  return vec2(0.0, (rise + roll) * box);
}

void main() {
  vec2 uv = (FlutterFragCoord().xy - uOrigin) / uDrawn;
  vec2 p = uv * IMG;
  vec4 mask = texture(uMask, uv);
  float water = mask.r;
  float cloud = mask.g;

  // Waves grow and slow toward the viewer: `s` is 0.35 at the horizon, 1.35 at the bottom.
  float s = 0.35 + smoothstep(400.0, 793.0, p.y);
  vec2 d = vec2(0.0);
  d.y += water * s * 1.6 * (0.6 * sin(p.x * 0.045 / s + p.y * 0.11 / s - turn(3.0))
                          + 0.4 * sin(p.x * 0.021 / s - p.y * 0.17 / s + turn(2.0)));
  d.x += water * s * 1.8 * sin(p.y * 0.13 / s + p.x * 0.01 + turn(4.0));

  // Clouds billow in place, slowly.
  d.x += cloud * (2.4 * sin(p.y * 0.04 + p.x * 0.006 + turn(1.0)) + 1.4 * sin(p.y * 0.09 - turn(2.0)));
  d.y += cloud * 1.2 * sin(p.x * 0.03 + turn(1.0));

  // The castle's banners, the ships' pennants, and the ships on the swell.
  vec2 m = vec2(0.0);
  m.y += banner(p, 1648.0, 30.0, 145.0, 38.0, 4.0, 18.0);
  m.y += banner(p, 1440.0, 160.0, 62.0, 30.0, 3.0, 20.0);
  m.y += banner(p, 1805.0, 158.0, 78.0, 34.0, 3.0, 19.0);
  m.y += banner(p, 988.0, 470.0, 44.0, 20.0, 1.5, 21.0);
  m.y += banner(p, 1232.0, 486.0, 110.0, 42.0, 2.0, 18.0);
  m.y += banner(p, 1185.0, 515.0, 32.0, 16.0, 1.5, 22.0);
  // The big ship's hull rides the swell; the motion fades out up its sails,
  // where the cliff shows through the rigging.
  m += ship(p, 1130.0, 470.0, 1345.0, 712.0, 1.0, 3.0, 0.0) * smoothstep(565.0, 640.0, p.y);
  m += ship(p, 935.0, 470.0, 1035.0, 576.0, 2.0, 3.0, 2.1);
  m += ship(p, 800.0, 495.0, 850.0, 540.0, 1.2, 3.0, 4.2);
  // Move here if this pixel is cloth, or if the cloth swings over it.
  float cloth = max(mask.b, texture(uMask, (p - m) / IMG).b);
  d += smoothstep(0.15, 0.6, cloth) * m;

  vec4 c = texture(uImage, (p - d) / IMG);

  // Sunlight on the water glints where the painting already has gold.
  float gold = smoothstep(0.45, 0.8, c.r) * smoothstep(0.3, 0.6, c.g) * (1.0 - smoothstep(0.35, 0.55, c.b));
  float sparkle = sin(p.x * 0.21 / s + turn(5.0)) * sin(p.y * 0.53 / s - turn(3.0)) * sin((p.x + p.y) * 0.13 + turn(2.0));
  c.rgb += water * gold * (0.1 * sparkle + 0.35 * smoothstep(0.5, 0.95, sparkle)) * vec3(1.0, 0.85, 0.5);

  // Tiny glints twinkle all over the water, each at its own pace: smaller
  // toward the horizon, warmer and denser in the sun's path.
  // Rows of a fixed height, each cut into cells whose width grows toward the
  // viewer, keep every glint a small level fleck.
  float row = floor(p.y / 5.0);
  float rs = 0.35 + smoothstep(400.0, 793.0, row * 5.0 + 2.5);
  float cell = 9.0 * rs;
  vec2 q = vec2(floor(p.x / cell), row);
  float h = hash(q);
  float path = 1.0 - smoothstep(60.0, 260.0, abs(p.x - 1200.0 + (p.y - 400.0) * 0.1));
  if (h > 0.86 - 0.08 * path) {
    vec2 at = vec2(hash(q + 17.0) * 0.6 + 0.2, 0.5);
    vec2 off = (vec2(fract(p.x / cell), fract(p.y / 5.0)) - at) * vec2(cell / (1.6 * rs), 5.0);
    float spot = 1.0 - smoothstep(0.3, 1.0, length(off));
    float twinkle = pow(max(0.0, sin(turn(4.0 + floor(hash(q + 7.0) * 6.0)) + h * 40.0)), 14.0);
    c.rgb += water * spot * twinkle * (0.32 + 0.28 * path) * mix(vec3(0.85, 0.95, 1.0), vec3(1.0, 0.9, 0.6), path);
  }

  // A faint cloud shadow drifts across the scene once a loop, and the light
  // warms and cools a touch.
  float shade = smoothstep(0.55, 1.0, sin(p.x * 0.0032 + p.y * 0.0012 - turn(1.0) + 0.6 * sin(p.y * 0.007)));
  c.rgb *= 1.0 - 0.03 * shade * (1.0 - cloud * 0.5);
  c.rgb *= 1.0 + 0.012 * sin(turn(1.0) + 1.0) * vec3(1.0, 0.55, 0.1);

  // The sun's glow breathes.
  float glow = 1.0 - smoothstep(60.0, 220.0, distance(p, vec2(1285.0, 258.0)));
  c.rgb += glow * glow * 0.035 * (1.0 + sin(turn(2.0))) * vec3(1.0, 0.75, 0.35);

  fragColor = vec4(c.rgb, 1.0);
}
