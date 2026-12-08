// Synthesizes every sound in the game into assets/sounds/*.wav:
//   dart run tool/sounds.dart
//
// No recordings: brass is built from harmonics whose filter opens as the note
// swells, harps from plucked partials, drums from pitch-swept bodies, bells and
// metal from their real (inharmonic) overtone ratios, wind and sea from shaped
// noise, all placed in a stereo hall. The same code always makes the same files.
//
// Rules for "not annoying": soft attacks, nothing bright above ~7 kHz, short
// for anything that happens often, big and reverberant only for big moments,
// and loud relative to each other as listed in `sounds` at the bottom.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const sr = 44100;
const tau = 2 * math.pi;
final _rng = math.Random(1977);

double _noise() => _rng.nextDouble() * 2 - 1;
int _n(double seconds) => (seconds * sr).round();

/// A mono signal.
typedef Mono = Float64List;

Mono mono(double seconds) => Float64List(_n(seconds));

/// Adds `src` into `dst` starting at `at` seconds.
void mix(Mono dst, Mono src, {double at = 0, double gain = 1}) {
  final o = _n(at);
  for (var i = 0; i < src.length && o + i < dst.length; i++) {
    if (o + i >= 0) dst[o + i] += src[i] * gain;
  }
}

/// Attack / hold / exponential release envelope, in seconds.
double env(double t, {double attack = 0.005, double hold = 0, double decay = 0.3, double release = 0, double end = double.infinity}) {
  double v;
  if (t < attack) {
    v = math.sin(t / attack * math.pi / 2); // smooth, never a click
    v *= v;
  } else if (t < attack + hold) {
    v = 1;
  } else {
    v = math.exp(-(t - attack - hold) / decay);
  }
  if (t > end) v *= math.max(0, 1 - (t - end) / math.max(release, 1e-3));
  return v;
}

// ---------------------------------------------------------------------------
// Filters

class Biquad {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, z1 = 0, z2 = 0;
  Biquad.lowpass(double f, [double q = 0.707]) {
    _set(f, q, 'lp');
  }
  Biquad.highpass(double f, [double q = 0.707]) {
    _set(f, q, 'hp');
  }
  Biquad.bandpass(double f, [double q = 1]) {
    _set(f, q, 'bp');
  }
  void _set(double f, double q, String type) {
    final w = tau * math.min(f, sr * 0.45) / sr, c = math.cos(w), al = math.sin(w) / (2 * q), a0 = 1 + al;
    switch (type) {
      case 'lp':
        b0 = (1 - c) / 2 / a0;
        b1 = (1 - c) / a0;
        b2 = b0;
      case 'hp':
        b0 = (1 + c) / 2 / a0;
        b1 = -(1 + c) / a0;
        b2 = b0;
      default:
        b0 = al / a0;
        b1 = 0;
        b2 = -al / a0;
    }
    a1 = -2 * c / a0;
    a2 = (1 - al) / a0;
  }

  void retune(double f, double q, String type) => _set(f, q, type);

  double call(double x) {
    final y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
  }
}

Mono filtered(Mono x, Biquad f) {
  for (var i = 0; i < x.length; i++) {
    x[i] = f(x[i]);
  }
  return x;
}

Mono lowpass(Mono x, double f) => filtered(filtered(x, Biquad.lowpass(f)), Biquad.lowpass(f));

// ---------------------------------------------------------------------------
// Instruments

/// A plucked string (harp, lute): partials that die faster the higher they are.
Mono pluck(double f, {double dur = 1.6, double bright = 1, double decay = 0.9}) {
  final out = mono(dur);
  for (var k = 1; k <= 24 && f * k < 7000; k++) {
    final fk = f * k * math.sqrt(1 + 0.00015 * k * k);
    final amp = math.pow(k, -1.25) * math.exp(-(k - 1) / (3 + 5 * bright));
    final d = decay / (1 + 0.35 * (k - 1) * f / 300);
    final ph = _rng.nextDouble() * tau;
    for (var i = 0; i < out.length; i++) {
      final t = i / sr;
      out[i] += amp * math.sin(tau * fk * t + ph) * env(t, attack: 0.003, decay: d);
    }
  }
  return out;
}

/// Brass: a stack of saw-like voices whose harmonics open with the swell.
Mono brass(
  List<double> notes, {
  double dur = 2,
  double attack = 0.25,
  double hold = 1,
  double release = 0.6,
  double bright = 1,
  double glide = 0,
  double vibrato = 0.004,
}) {
  final out = mono(dur);
  for (final f0 in notes) {
    for (final detune in const [-0.0025, 0.0025]) {
      final phases = List<double>.generate(40, (_) => _rng.nextDouble() * tau);
      var ph = 0.0;
      for (var i = 0; i < out.length; i++) {
        final t = i / sr;
        final e = env(t, attack: attack, hold: hold, decay: 9, release: release, end: attack + hold);
        if (e < 1e-5 && t > attack) continue;
        final vib = 1 + vibrato * math.sin(tau * 5.2 * t) * math.min(1, t / 0.5);
        final f = f0 * (1 + detune) * vib * (1 + glide * math.min(1, t / dur));
        ph += f / sr;
        // The brighter the swell, the more harmonics: a brass player blowing harder.
        final cut = 250 + 2600 * bright * e;
        var s = 0.0;
        for (var k = 1; k < 40 && f * k < 6500; k++) {
          s += math.sin(tau * ph * k + phases[k]) / k * math.exp(-(k * f) / cut);
        }
        out[i] += s * e;
      }
    }
  }
  return out;
}

/// A drum body: a pitch drop from `from` to `to` Hz, a few membrane modes, a soft stick.
Mono drum(double from, double to, {double decay = 0.4, double dur = 1.5, double stick = 0.3, double drop = 0.06}) {
  final out = mono(dur);
  var ph = 0.0;
  final stickLp = Biquad.lowpass(1400);
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    final f = to + (from - to) * math.exp(-t / drop);
    ph += f / sr;
    final body =
        math.sin(tau * ph) + 0.35 * math.sin(tau * ph * 1.59) * math.exp(-t / (decay * 0.4)) + 0.18 * math.sin(tau * ph * 2.14) * math.exp(-t / (decay * 0.25));
    out[i] = body * env(t, attack: 0.002, decay: decay) + stick * stickLp(_noise()) * math.exp(-t / 0.018);
  }
  return out;
}

/// Sub-bass: a pure low sine that falls slightly, for speakers that can move air.
/// Felt more than heard; small TV speakers simply leave it out.
Mono sub(double f, {double dur = 2, double attack = 0.01, double decay = 0.8, double fall = 0.15}) {
  final out = mono(dur);
  var ph = 0.0;
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    ph += f * (1 - fall * math.min(1, t / dur)) / sr;
    out[i] = math.sin(tau * ph) * env(t, attack: attack, decay: decay);
  }
  return out;
}

/// A bell: partials at the ratios of a cast bell, each pair beating slowly.
Mono bell(double f, {double dur = 5, double decay = 3, double strike = 0.2}) {
  const ratios = [0.5, 1.0, 1.183, 1.506, 2.0, 2.514, 2.662, 3.011, 4.166];
  const amps = [0.55, 1.0, 0.65, 0.4, 0.45, 0.22, 0.18, 0.12, 0.06];
  final out = mono(dur);
  for (var p = 0; p < ratios.length; p++) {
    final fp = f * ratios[p];
    if (fp > 7000) continue;
    final d = decay / (0.6 + ratios[p] * 0.55);
    for (final beat in const [-0.35, 0.35]) {
      final ph = _rng.nextDouble() * tau;
      for (var i = 0; i < out.length; i++) {
        final t = i / sr;
        out[i] += 0.5 * amps[p] * math.sin(tau * (fp + beat) * t + ph) * env(t, attack: 0.004, decay: d);
      }
    }
  }
  final lp = Biquad.lowpass(3000);
  for (var i = 0; i < _n(0.05) && i < out.length; i++) {
    out[i] += strike * lp(_noise()) * math.exp(-i / sr / 0.008);
  }
  return out;
}

/// Struck metal (anvil, coin, shield): the modes of a free bar.
Mono metal(double f, {double dur = 1.5, double decay = 0.8, double tone = 6000}) {
  const ratios = [1.0, 2.756, 5.404, 8.933];
  const amps = [1.0, 0.5, 0.25, 0.12];
  final out = mono(dur);
  for (var p = 0; p < ratios.length; p++) {
    final fp = f * ratios[p];
    if (fp > tone) continue;
    final d = decay / (1 + p * 0.9);
    final ph = _rng.nextDouble() * tau;
    for (var i = 0; i < out.length; i++) {
      final t = i / sr;
      out[i] += amps[p] * math.sin(tau * fp * t + ph) * env(t, attack: 0.001, decay: d);
    }
  }
  return lowpass(out, tone);
}

/// Noise through a band that moves: `center(t)` in Hz, `amp(t)`.
Mono band(double dur, double Function(double t) center, double Function(double t) amp, {double q = 0.8}) {
  final out = mono(dur);
  final f = Biquad.bandpass(500, q);
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    if (i % 32 == 0) f.retune(center(t), q, 'bp');
    out[i] = f(_noise()) * amp(t);
  }
  return out;
}

/// One coin striking another: a click of filtered noise and a few random
/// metal overtones that die within a few hundredths of a second. Too short to
/// be heard as a pitch, so many of them never add up to a whistle.
Mono coin({double size = 1}) {
  final out = mono(0.12);
  final click = Biquad.bandpass(3500 + 2500 * _rng.nextDouble(), 0.9);
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    out[i] = click(_noise()) * math.exp(-t / 0.004) * 0.9;
  }
  for (var k = 0; k < 4; k++) {
    final f = (2600 + 3600 * _rng.nextDouble()) / size, d = 0.012 + 0.03 * _rng.nextDouble(), ph = _rng.nextDouble() * tau;
    for (var i = 0; i < out.length; i++) {
      final t = i / sr;
      out[i] += 0.3 * math.sin(tau * f * t + ph) * math.exp(-t / d);
    }
  }
  return lowpass(out, 7000);
}

/// A handful of coins settling.
Mono coins(int count, {double spread = 0.35, double dur = 1.2}) {
  final out = mono(dur);
  for (var c = 0; c < count; c++) {
    final at = spread * math.pow(_rng.nextDouble(), 1.6);
    mix(
      out,
      coin(size: 0.9 + 0.3 * _rng.nextDouble()),
      at: at,
      gain: 0.4 + 0.6 * _rng.nextDouble(),
    );
  }
  return out;
}

// ---------------------------------------------------------------------------
// The room: a stereo hall (Schroeder/Moorer, as in Freeverb).

class Stereo {
  final Mono l, r;
  Stereo(this.l, this.r);
}

Stereo hall(Mono dry, {double wet = 0.25, double size = 0.8, double damp = 0.35, double width = 1, double tail = 0}) {
  final n = dry.length + _n(tail);
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
  const allpasses = [556, 441, 341, 225];
  Mono channel(int spread) {
    final out = Float64List(n);
    final fb = size * 0.28 + 0.7, d = damp * 0.4;
    final cb = [for (final c in combs) Float64List(((c + spread) * sr / 44100).round())];
    final ci = List.filled(combs.length, 0), store = List.filled(combs.length, 0.0);
    final ab = [for (final a in allpasses) Float64List(((a + spread) * sr / 44100).round())];
    final ai = List.filled(allpasses.length, 0);
    final pre = Biquad.highpass(120); // keep the low end dry and tight
    for (var i = 0; i < n; i++) {
      final x = pre(i < dry.length ? dry[i] : 0.0) * 0.015;
      var y = 0.0;
      for (var c = 0; c < cb.length; c++) {
        final b = cb[c], o = b[ci[c]];
        store[c] = o * (1 - d) + store[c] * d;
        b[ci[c]] = x + store[c] * fb;
        ci[c] = (ci[c] + 1) % b.length;
        y += o;
      }
      for (var a = 0; a < ab.length; a++) {
        final b = ab[a], o = b[ai[a]];
        b[ai[a]] = y + o * 0.5;
        ai[a] = (ai[a] + 1) % b.length;
        y = o - y;
      }
      out[i] = y;
    }
    return out;
  }

  final wl = channel(0), wr = channel(23);
  final l = Float64List(n), r = Float64List(n);
  final w1 = wet * (width / 2 + 0.5), w2 = wet * ((1 - width) / 2);
  for (var i = 0; i < n; i++) {
    final x = i < dry.length ? dry[i] : 0.0;
    l[i] = x * (1 - wet * 0.5) + (wl[i] * w1 + wr[i] * w2) * 3;
    r[i] = x * (1 - wet * 0.5) + (wr[i] * w1 + wl[i] * w2) * 3;
  }
  return Stereo(l, r);
}

// ---------------------------------------------------------------------------
// Finishing: level, gentle saturation, trimmed tail, dithered 16-bit WAV.

Stereo finish(Stereo s, double peakDb) {
  final n = s.l.length;
  // Soft-saturate the sum a little, so peaks round off instead of spiking.
  var peak = 1e-9;
  for (var i = 0; i < n; i++) {
    peak = math.max(peak, math.max(s.l[i].abs(), s.r[i].abs()));
  }
  final pre = 1.4 / peak;
  for (var i = 0; i < n; i++) {
    s.l[i] = _tanh(s.l[i] * pre);
    s.r[i] = _tanh(s.r[i] * pre);
  }
  peak = 1e-9;
  for (var i = 0; i < n; i++) {
    peak = math.max(peak, math.max(s.l[i].abs(), s.r[i].abs()));
  }
  final g = math.pow(10, peakDb / 20) / peak;
  // Trim the silent tail, then fade the last 40 ms so nothing ends in a click.
  var end = n;
  final floor = math.pow(10, -66 / 20) / g;
  while (end > sr ~/ 10 && s.l[end - 1].abs() < floor && s.r[end - 1].abs() < floor) {
    end--;
  }
  final fade = _n(0.04);
  final l = Float64List(end), r = Float64List(end);
  for (var i = 0; i < end; i++) {
    final f = i > end - fade ? (end - i) / fade : 1.0;
    l[i] = s.l[i] * g * f;
    r[i] = s.r[i] * g * f;
  }
  return Stereo(l, r);
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

void writeWav(String path, Stereo s, {int rate = sr}) {
  final n = s.l.length;
  final data = ByteData(44 + n * 4);
  void str(int o, String v) {
    for (var i = 0; i < v.length; i++) {
      data.setUint8(o + i, v.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  data.setUint32(4, 36 + n * 4, Endian.little);
  str(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 2, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 4, Endian.little);
  data.setUint16(32, 4, Endian.little);
  data.setUint16(34, 16, Endian.little);
  str(36, 'data');
  data.setUint32(40, n * 4, Endian.little);
  int q(double x) => (x * 32767 + (_rng.nextDouble() - _rng.nextDouble())).round().clamp(-32768, 32767);
  for (var i = 0; i < n; i++) {
    data.setInt16(44 + i * 4, q(s.l[i]), Endian.little);
    data.setInt16(46 + i * 4, q(s.r[i]), Endian.little);
  }
  File(path).writeAsBytesSync(data.buffer.asUint8List());
}

// ---------------------------------------------------------------------------
// Notes (D is home: D major for triumph, D minor for loss).

const d2 = 73.42, a2 = 110.0, d3 = 146.83, f3 = 174.61, fs3 = 185.0, g3 = 196.0, a3 = 220.0, b3 = 246.94, cs4 = 277.18;
const d4 = 293.66, e4 = 329.63, fs4 = 369.99, g4 = 392.0, a4 = 440.0, b4 = 493.88, d5 = 587.33, fs5 = 739.99, a5 = 880.0, d6 = 1174.66;

// ---------------------------------------------------------------------------
// The sounds. Each returns a dry mono mix and how much hall it wants.

typedef Design = ({Mono dry, double wet, double size, double peakDb, double tail});

/// Moving the cursor: a tiny wooden tap, quiet enough to fade into the background.
/// Three of them, a little apart in pitch, so holding an arrow never machine-guns.
Design tick([double f = 1150]) {
  final m = mono(0.12);
  for (var i = 0; i < m.length; i++) {
    final t = i / sr;
    m[i] = math.sin(tau * f * t) * math.exp(-t / 0.011) + 0.25 * math.sin(tau * f * 2.096 * t) * math.exp(-t / 0.005);
  }
  mix(m, filtered(band(0.02, (_) => 3000, (t) => math.exp(-t / 0.003), q: 1.5), Biquad.lowpass(5000)), gain: 0.25);
  return (dry: m, wet: 0.08, size: 0.3, peakDb: -21, tail: 0.15);
}

Design focus() {
  // Moving between buttons: softer and a little higher than the map's tick.
  final m = mono(0.1);
  for (var i = 0; i < m.length; i++) {
    final t = i / sr;
    m[i] = env(t, attack: 0.002, decay: 0.014) * (math.sin(tau * 1620 * t) + 0.2 * math.sin(tau * 3240 * t));
  }
  return (dry: m, wet: 0.1, size: 0.3, peakDb: -24, tail: 0.15);
}

Design select() {
  final m = mono(0.8);
  mix(m, pluck(d5, dur: 0.8, decay: 0.35, bright: 0.6));
  mix(m, pluck(a5, dur: 0.8, decay: 0.3, bright: 0.5), at: 0.035, gain: 0.55);
  return (dry: m, wet: 0.18, size: 0.5, peakDb: -15, tail: 0.4);
}

Design back() {
  final m = mono(0.8);
  mix(m, pluck(a4, dur: 0.7, decay: 0.25, bright: 0.3));
  mix(m, pluck(d4, dur: 0.7, decay: 0.3, bright: 0.3), at: 0.06, gain: 0.8);
  return (dry: m, wet: 0.15, size: 0.5, peakDb: -17, tail: 0.4);
}

Design error() {
  // Not a buzzer: two dull knocks on wood.
  final m = mono(0.5);
  for (final at in const [0.0, 0.11]) {
    mix(m, drum(260, 200, decay: 0.05, dur: 0.2, stick: 0.5, drop: 0.01), at: at, gain: at == 0 ? 1 : 0.7);
  }
  return (dry: lowpass(m, 2500), wet: 0.12, size: 0.4, peakDb: -15, tail: 0.3);
}

Design claim() {
  // You claim a land: one drum tap and a harp note. Lands are claimed every
  // second or so, so this stays short and nearly dry: no tail to pile up.
  final m = mono(0.9);
  mix(m, drum(150, 90, decay: 0.12, stick: 0.25, dur: 0.5));
  mix(m, sub(60, dur: 0.4, decay: 0.1), gain: 0.3);
  mix(m, pluck(a4, decay: 0.45, bright: 0.5, dur: 0.9), at: 0.03, gain: 0.5);
  return (dry: m, wet: 0.1, size: 0.4, peakDb: -13, tail: 0.25);
}

Design stockpile() {
  final m = mono(1.4);
  mix(m, drum(120, 70, decay: 0.12, stick: 0.5, drop: 0.03));
  mix(m, coins(7), at: 0.04, gain: 0.5);
  return (dry: m, wet: 0.2, size: 0.6, peakDb: -12, tail: 0.8);
}

Design produce() {
  // The harvest is in: a rising harp arpeggio and a small chime.
  final m = mono(2.4);
  final notes = [d4, fs4, a4, d5];
  for (var i = 0; i < notes.length; i++) {
    mix(m, pluck(notes[i], decay: 1.2, bright: 0.7), at: i * 0.075, gain: 0.6 + i * 0.1);
  }
  mix(m, bell(d6, dur: 1.8, decay: 1.2, strike: 0), at: 0.32, gain: 0.12);
  return (dry: m, wet: 0.3, size: 0.75, peakDb: -12, tail: 1.2);
}

// The harvest, one sound per good, each about a second, played as that good
// comes in across the map.

Design gold() {
  // Coins dropped into a purse, over a soft harp note.
  final m = mono(1.3);
  mix(m, coins(9, spread: 0.45));
  mix(m, pluck(a5, decay: 0.5, bright: 0.4, dur: 1.0), at: 0.02, gain: 0.25);
  return (dry: m, wet: 0.2, size: 0.55, peakDb: -14, tail: 0.6);
}

Design iron() {
  // A hammer on an anvil: two rings, the second lighter.
  final m = mono(1.4);
  mix(m, metal(980, dur: 1.2, decay: 0.55, tone: 5200));
  mix(m, drum(320, 220, decay: 0.03, stick: 0.6, dur: 0.15, drop: 0.01), gain: 0.35);
  mix(m, metal(980, dur: 1.0, decay: 0.4, tone: 5200), at: 0.3, gain: 0.5);
  mix(m, drum(320, 220, decay: 0.03, stick: 0.6, dur: 0.15, drop: 0.01), at: 0.3, gain: 0.2);
  return (dry: m, wet: 0.18, size: 0.55, peakDb: -16, tail: 0.6);
}

Design coal() {
  // Lumps tumbling onto a heap: dull low knocks over a short gravelly rush.
  final m = mono(1.2);
  mix(m, lowpass(band(0.5, (t) => 700 - 300 * t, (t) => math.exp(-t / 0.18), q: 0.6), 1600), gain: 0.35);
  for (var k = 0; k < 9; k++) {
    final at = 0.5 * math.pow(_rng.nextDouble(), 1.4);
    final f = 140 + 120 * _rng.nextDouble();
    mix(m, drum(f * 1.5, f, decay: 0.035, stick: 0.5, dur: 0.18, drop: 0.008), at: at, gain: 0.35 + 0.5 * _rng.nextDouble());
  }
  return (dry: lowpass(m, 2400), wet: 0.15, size: 0.5, peakDb: -15, tail: 0.5);
}

Design timber() {
  // Two axe chops into a log: a woody knock with a split of noise.
  final m = mono(1.2);
  for (final (at, g) in const [(0.0, 1.0), (0.34, 0.8)]) {
    mix(m, drum(420, 260, decay: 0.05, stick: 0.7, dur: 0.25, drop: 0.012), at: at, gain: g);
    mix(m, filtered(band(0.12, (_) => 1800, (t) => math.exp(-t / 0.02), q: 0.9), Biquad.lowpass(3500)), at: at + 0.005, gain: 0.5 * g);
  }
  return (dry: m, wet: 0.15, size: 0.5, peakDb: -15, tail: 0.5);
}

Design horses() {
  // Clip-clop: hooves on a road, high and low knocks in a trot.
  final m = mono(1.3);
  for (var k = 0; k < 6; k++) {
    final at = k * 0.17 + (k.isOdd ? 0.02 : 0);
    final f = k.isEven ? 900.0 : 650.0;
    mix(m, filtered(band(0.06, (_) => f, (t) => math.exp(-t / 0.012), q: 3), Biquad.lowpass(3000)), at: at, gain: (k.isEven ? 1 : 0.75) * (1 - k * 0.08));
    mix(m, drum(f * 0.45, f * 0.35, decay: 0.025, stick: 0.1, dur: 0.1, drop: 0.005), at: at, gain: 0.3);
  }
  return (dry: m, wet: 0.16, size: 0.5, peakDb: -15, tail: 0.5);
}

Design build() {
  // Stone on stone, then the brass of a new city.
  final m = mono(3.2);
  for (final at in const [0.0, 0.26]) {
    mix(m, drum(95, 60, decay: 0.1, stick: 0.2, dur: 0.6), at: at, gain: at == 0 ? 1 : 0.8);
    mix(m, band(0.3, (_) => 1500, (t) => math.exp(-t / 0.05) * 0.5, q: 0.6), at: at);
  }
  mix(m, sub(50, dur: 0.6, decay: 0.15), gain: 0.5);
  mix(m, sub(50, dur: 0.6, decay: 0.15), at: 0.26, gain: 0.4);
  mix(m, brass([d3, fs3, a3, d4], dur: 2.7, attack: 0.35, hold: 1.0, release: 0.8, bright: 0.8), at: 0.45, gain: 0.32);
  mix(m, sub(d2, dur: 2.7, attack: 0.35, decay: 1.2, fall: 0), at: 0.45, gain: 0.3);
  return (dry: m, wet: 0.3, size: 0.8, peakDb: -9, tail: 1.5);
}

Design plunder() {
  // A stockpile captured: a chest lid slams, its coins pour out and thin away,
  // under one low brass hit for the victor.
  final m = mono(2.6);
  mix(m, drum(95, 52, decay: 0.22, stick: 0.5, drop: 0.03));
  mix(m, sub(48, dur: 0.8, attack: 0.004, decay: 0.3), gain: 0.7);
  mix(m, filtered(band(0.25, (_) => 900, (t) => math.exp(-t / 0.04), q: 0.7), Biquad.lowpass(2500)), gain: 0.5);
  // The pour: dense at first, then a few stragglers.
  for (var c = 0; c < 46; c++) {
    final at = 0.08 + 1.1 * math.pow(_rng.nextDouble(), 2.2);
    mix(
      m,
      coin(size: 0.8 + 0.5 * _rng.nextDouble()),
      at: at,
      gain: (0.25 + 0.35 * _rng.nextDouble()) * (1.2 - at / 1.3),
    );
  }
  mix(m, brass([d2, a2, d3], dur: 1.6, attack: 0.05, hold: 0.25, release: 0.8, bright: 0.6), gain: 0.22);
  return (dry: m, wet: 0.22, size: 0.7, peakDb: -10, tail: 1.0);
}

Design weapon() {
  final m = mono(2.2);
  mix(m, metal(620, dur: 2, decay: 1.1));
  mix(m, metal(620, dur: 1.6, decay: 0.8), at: 0.24, gain: 0.45);
  mix(m, drum(180, 120, decay: 0.06, stick: 0.4, dur: 0.3), gain: 0.5);
  mix(m, sub(60, dur: 0.6, decay: 0.12), gain: 0.4);
  return (dry: m, wet: 0.25, size: 0.7, peakDb: -12, tail: 1.2);
}

Design boat() {
  // Water against a hull, and the creak of timber.
  final m = mono(2.4);
  mix(
    m,
    lowpass(
      band(
        2.4,
        (t) => 500 + 200 * math.sin(t * 3),
        (t) => math.pow(math.sin(math.min(1, t / 2.4) * math.pi), 1.5) * (0.6 + 0.4 * math.sin(tau * 1.1 * t)),
        q: 0.5,
      ),
      1200,
    ),
  );
  final creak = mono(0.7);
  var ph = 0.0;
  for (var i = 0; i < creak.length; i++) {
    final t = i / sr;
    ph += (170 - 40 * t) / sr;
    final stick = math.pow(0.5 + 0.5 * math.sin(tau * 28 * t), 6);
    creak[i] = math.sin(tau * ph) * stick * math.sin(t / 0.7 * math.pi);
  }
  mix(m, lowpass(creak, 1800), at: 0.5, gain: 0.35);
  return (dry: m, wet: 0.2, size: 0.6, peakDb: -13, tail: 0.8);
}

Design march() {
  // A weapon or horse on the move: soft, muffled drum steps.
  final m = mono(1.6);
  for (var i = 0; i < 4; i++) {
    mix(m, drum(190, 150, decay: 0.07, stick: 0.6, dur: 0.3, drop: 0.01), at: i * 0.22, gain: 1 - i * 0.18);
  }
  return (dry: lowpass(m, 1800), wet: 0.22, size: 0.6, peakDb: -15, tail: 0.6);
}

Design trade() {
  final m = mono(1.6);
  mix(m, coins(4, spread: 0.2), gain: 0.5);
  final notes = [d5, fs5, a5];
  for (var i = 0; i < notes.length; i++) {
    mix(m, pluck(notes[i], decay: 0.6, bright: 0.5, dur: 1.2), at: 0.08 + i * 0.07, gain: 0.5);
  }
  return (dry: m, wet: 0.25, size: 0.6, peakDb: -13, tail: 0.8);
}

Design offer() {
  final m = mono(2);
  mix(m, bell(a5 / 2, dur: 1.6, decay: 0.9, strike: 0.05), gain: 0.6);
  mix(m, bell(d6 / 2, dur: 1.6, decay: 0.9, strike: 0.05), at: 0.16, gain: 0.5);
  return (dry: lowpass(m, 5000), wet: 0.3, size: 0.6, peakDb: -16, tail: 0.8);
}

Design attack() {
  // To war: three taiko strokes under a low brass call.
  final m = mono(2.2);
  mix(m, drum(110, 62, decay: 0.45, stick: 0.3));
  mix(m, drum(110, 62, decay: 0.3, stick: 0.25), at: 0.17, gain: 0.55);
  mix(m, drum(120, 60, decay: 0.6, stick: 0.35), at: 0.36, gain: 1.1);
  mix(m, sub(46, dur: 1.8, attack: 0.008, decay: 0.7), at: 0.36, gain: 0.9);
  mix(m, sub(d2 / 2, dur: 1.8, attack: 0.4, decay: 0.9, fall: 0), at: 0.1, gain: 0.35);
  mix(m, brass([d2, a2, d3], dur: 1.8, attack: 0.5, hold: 0.4, release: 0.7, bright: 0.7), at: 0.1, gain: 0.3);
  return (dry: m, wet: 0.28, size: 0.85, peakDb: -7, tail: 1.4);
}

Design conquered() {
  // The land falls: a deep impact and a short, bright major chord.
  final m = mono(3.2);
  mix(m, drum(72, 36, decay: 1.0, stick: 0.4, drop: 0.09));
  mix(m, sub(42, dur: 3, attack: 0.006, decay: 1.2, fall: 0.25), gain: 1.1);
  mix(m, filtered(band(1.2, (_) => 400, (t) => math.exp(-t / 0.22), q: 0.5), Biquad.lowpass(900)), gain: 0.5);
  mix(m, brass([d3, a3, d4, fs4], dur: 2.6, attack: 0.08, hold: 0.45, release: 1.0, bright: 1.1), at: 0.05, gain: 0.3);
  return (dry: m, wet: 0.33, size: 0.88, peakDb: -6, tail: 2);
}

Design repelled() {
  // Held: a thud on a shield and a sinking minor chord.
  final m = mono(2.8);
  mix(m, drum(95, 55, decay: 0.3, stick: 0.3));
  mix(m, sub(48, dur: 2, attack: 0.008, decay: 0.5), gain: 0.8);
  mix(m, metal(410, dur: 1.2, decay: 0.45, tone: 4000), gain: 0.35);
  mix(m, brass([d3, f3, a3], dur: 2.4, attack: 0.18, hold: 0.5, release: 1.0, bright: 0.55, glide: -0.035), at: 0.08, gain: 0.32);
  return (dry: m, wet: 0.3, size: 0.85, peakDb: -8, tail: 1.6);
}

Design year() {
  // A distant church bell: the seasons turn.
  final m = mono(6);
  mix(m, bell(g3, dur: 6, decay: 4.2));
  mix(m, sub(g3 / 4, dur: 5, attack: 0.02, decay: 2.5, fall: 0), gain: 0.35);
  return (dry: lowpass(m, 4500), wet: 0.42, size: 0.92, peakDb: -12, tail: 2.5);
}

Design skipped() {
  // A hard winter or a storm: a gust of wind and a low, dark bell.
  final m = mono(3.6);
  mix(m, band(3.4, (t) => 350 + 600 * math.sin(math.min(1, t / 3.4) * math.pi), (t) => math.pow(math.sin(math.min(1, t / 3.4) * math.pi), 2) * 0.8, q: 1.2));
  mix(m, bell(d3, dur: 3.2, decay: 2.4, strike: 0.05), at: 0.35, gain: 0.35);
  mix(m, sub(d2 / 2, dur: 3.2, attack: 0.6, decay: 1.5, fall: 0), at: 0.2, gain: 0.4);
  return (dry: m, wet: 0.35, size: 0.9, peakDb: -13, tail: 2);
}

Design turn() {
  // Your turn: a mellow horn call across a valley.
  final m = mono(2.8);
  mix(m, brass([a3], dur: 0.9, attack: 0.12, hold: 0.32, release: 0.3, bright: 0.45, vibrato: 0.003));
  mix(m, brass([d4], dur: 1.9, attack: 0.12, hold: 0.75, release: 0.7, bright: 0.5, vibrato: 0.005), at: 0.5);
  return (dry: m, wet: 0.38, size: 0.9, peakDb: -12, tail: 2);
}

Design eliminated() {
  // A lord falls: a gong and a slow minor descent.
  final m = mono(4.8);
  final gong = mono(4.5);
  const ratios = [1.0, 1.52, 2.03, 2.61, 3.27, 4.11];
  for (var p = 0; p < ratios.length; p++) {
    final ph = _rng.nextDouble() * tau;
    for (var i = 0; i < gong.length; i++) {
      final t = i / sr;
      // Gong partials bloom a moment after the strike, the higher ones later.
      final bloom = 1 - math.exp(-t / (0.02 + p * 0.06));
      gong[i] += math.sin(tau * 98 * ratios[p] * t + ph) * bloom * math.exp(-t / (2.6 / (1 + p * 0.4))) / (1 + p * 0.5);
    }
  }
  mix(m, lowpass(gong, 3000), gain: 0.6);
  mix(m, sub(36.7, dur: 4.5, attack: 0.03, decay: 2.2, fall: 0.05), gain: 0.7);
  mix(m, brass([d4, f3, a3], dur: 1.6, attack: 0.3, hold: 0.5, release: 0.6, bright: 0.45), at: 0.4, gain: 0.22);
  mix(m, brass([cs4, e4 / 2, a3], dur: 2.6, attack: 0.3, hold: 0.8, release: 1.2, bright: 0.4), at: 1.6, gain: 0.22);
  return (dry: m, wet: 0.38, size: 0.92, peakDb: -9, tail: 2.5);
}

Design victory() {
  // The crown: a timpani roll into a brass fanfare, I - IV - V - I, bells at the end.
  final m = mono(8);
  for (var i = 0; i < 24; i++) {
    final at = i * 0.05;
    mix(m, drum(80, 73, decay: 0.25, stick: 0.15, dur: 0.6, drop: 0.02), at: at, gain: 0.15 + 0.6 * i / 24);
  }
  mix(m, drum(90, 70, decay: 0.8, stick: 0.3), at: 1.2, gain: 1.2);
  const chords = [
    (0.0, 1.0, [d3, a3, d4, fs4]),
    (1.0, 0.6, [g3, b3, d4, g4]),
    (1.6, 0.6, [a2, a3, cs4, e4]),
    (2.2, 2.4, [d3, a3, d4, fs4, a4]),
  ];
  for (final (at, hold, notes) in chords) {
    mix(
      m,
      brass(notes, dur: hold + 1.8, attack: at == 0 ? 0.4 : 0.07, hold: hold, release: at < 2 ? 0.12 : 1.6, bright: 1.0),
      at: 1.2 + at,
      gain: 0.26,
    );
  }
  mix(m, brass([a4, d5], dur: 3.8, attack: 0.1, hold: 2.0, release: 1.6, bright: 0.9), at: 3.4, gain: 0.16);
  for (var i = 0; i < 3; i++) {
    mix(m, bell([d5, a4, d6 / 2][i], dur: 3, decay: 2, strike: 0.05), at: 3.4 + i * 0.25, gain: 0.12);
  }
  mix(m, drum(90, 70, decay: 0.9, stick: 0.3), at: 3.4, gain: 1.0);
  mix(m, sub(d2 / 2, dur: 1.6, attack: 0.01, decay: 0.8, fall: 0.05), at: 1.2, gain: 0.9);
  mix(m, sub(d2 / 2, dur: 4.5, attack: 0.01, decay: 2.2, fall: 0), at: 3.4, gain: 0.9);
  return (dry: m, wet: 0.33, size: 0.9, peakDb: -5, tail: 2.5);
}

/// A seamless loop of wind over the land and the sea at its edges.
Stereo ambience() {
  const len = 32.0, xf = 3.0;
  Mono layer() {
    final m = mono(len + xf);
    final seed = _rng.nextDouble() * 100;
    double lfo(double t, double a, double b) => 0.5 + 0.5 * (0.6 * math.sin(tau * t / a + seed) + 0.4 * math.sin(tau * t / b + seed * 2));
    mix(m, band(len + xf, (t) => 260 + 420 * lfo(t, 11, 7.3), (t) => 0.35 + 0.65 * lfo(t, 13, 5.1), q: 0.9), gain: 0.5);
    final surf = band(len + xf, (_) => 380, (t) => math.pow(0.5 + 0.5 * math.sin(tau * t / 8 + seed + 1.7 * math.sin(tau * t / 31)), 3).toDouble(), q: 0.35);
    mix(m, lowpass(surf, 900), gain: 0.9);
    // The sea's weight, for speakers that reach down to it.
    final rumble = band(len + xf, (_) => 55, (t) => math.pow(0.5 + 0.5 * math.sin(tau * t / 8 + seed + 1.7 * math.sin(tau * t / 31)), 2).toDouble(), q: 0.7);
    mix(m, lowpass(rumble, 120), gain: 2.5);
    // Crossfade the extra tail into the start so the loop has no seam.
    final out = mono(len);
    final x = _n(xf);
    for (var i = 0; i < out.length; i++) {
      out[i] = m[i];
      if (i < x) {
        final f = i / x;
        out[i] = m[i] * math.sin(f * math.pi / 2) + m[out.length + i] * math.cos(f * math.pi / 2);
      }
    }
    return out;
  }

  final s = Stereo(layer(), layer());
  var peak = 1e-9;
  for (var i = 0; i < s.l.length; i++) {
    peak = math.max(peak, math.max(s.l[i].abs(), s.r[i].abs()));
  }
  final g = math.pow(10, -20 / 20) / peak;
  for (var i = 0; i < s.l.length; i++) {
    s.l[i] *= g;
    s.r[i] *= g;
  }
  return s;
}

// ---------------------------------------------------------------------------
// Music: public-domain pieces, arranged for the same orchestra as the effects
// but brisker. Notes are MIDI numbers (60 = middle C).

double hz(num m) => 440 * math.pow(2, (m - 69) / 12).toDouble();

/// A string section: detuned, band-limited saws (cheap enough for long pieces),
/// softened by a filter, with a little vibrato once the note has settled.
Mono strings(List<double> notes, {double dur = 2, double attack = 0.08, double hold = 1, double release = 0.4, double cut = 2400, double vibrato = 0.004}) {
  final out = mono(dur);
  final lp1 = Biquad.lowpass(cut), lp2 = Biquad.lowpass(cut);
  final end = attack + hold;
  for (final f0 in notes) {
    for (final d in const [-0.006, 0.0, 0.0065]) {
      var ph = _rng.nextDouble();
      for (var i = 0; i < out.length; i++) {
        final t = i / sr;
        if (t > end + release * 5) break;
        final f = f0 * (1 + d) * (1 + vibrato * math.sin(tau * 5.6 * t) * math.min(1, t / 0.4));
        final dt = f / sr;
        ph += dt;
        if (ph >= 1) ph -= 1;
        var v = 2 * ph - 1;
        // PolyBLEP: round the saw's jump so it doesn't alias.
        if (ph < dt) {
          final x = ph / dt;
          v -= x + x - x * x - 1;
        } else if (ph > 1 - dt) {
          final x = (ph - 1) / dt;
          v -= x * x + x + x + 1;
        }
        out[i] += v / 3;
      }
    }
  }
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    out[i] = lp2(lp1(out[i])) * env(t, attack: attack, hold: hold, decay: 30, release: release, end: end);
  }
  return out;
}

Mono snare({double decay = 0.11}) {
  final out = mono(0.4);
  final bp = Biquad.bandpass(2600, 0.6);
  for (var i = 0; i < out.length; i++) {
    final t = i / sr;
    out[i] = 0.5 * math.sin(tau * 190 * t) * math.exp(-t / 0.04) + bp(_noise()) * math.exp(-t / decay) * 1.4;
  }
  return lowpass(out, 6000);
}

Mono kick() => drum(105, 48, decay: 0.2, stick: 0.15, drop: 0.035);

/// Places notes on a beat grid.
class Score {
  final Mono out;
  final double beat; // seconds per beat
  Score(double seconds, double bpm) : out = mono(seconds), beat = 60 / bpm;
  void put(Mono m, double atBeat, [double gain = 1]) => mix(out, m, at: atBeat * beat, gain: gain);
}

/// A march band behind a melody: bass on 1 and 3, chord stabs and snare on 2 and 4.
void marchBand(Score sc, List<(double at, List<int> chord, int root, int fifth)> bars, {double stab = 0.22, double barBeats = 4}) {
  for (final (at, chord, root, fifth) in bars) {
    final notes = [for (final n in chord) hz(n)];
    sc.put(brass([hz(root)], dur: 0.6, attack: 0.02, hold: sc.beat * 0.55, release: 0.1, bright: 0.55), at, 0.5);
    sc.put(kick(), at, 0.55);
    if (barBeats >= 4) {
      sc.put(brass([hz(fifth)], dur: 0.6, attack: 0.02, hold: sc.beat * 0.55, release: 0.1, bright: 0.55), at + 2, 0.45);
      sc.put(kick(), at + 2, 0.4);
    }
    for (final b in [1.0, 3.0]) {
      if (b >= barBeats) continue;
      sc.put(strings(notes, dur: 0.6, attack: 0.012, hold: sc.beat * 0.45, release: 0.08, cut: 3200, vibrato: 0), at + b, stab);
      sc.put(snare(), at + b, 0.22);
    }
  }
}

/// A melody on trumpet, doubled softly by strings an octave up.
void melody(Score sc, List<(int note, double beats)> notes, {double start = 0, double gain = 0.5, double legato = 0.88}) {
  var at = start;
  for (final (n, len) in notes) {
    if (n > 0) {
      final secs = len * sc.beat;
      sc.put(brass([hz(n)], dur: secs + 0.5, attack: 0.025, hold: math.max(0.02, secs * legato - 0.03), release: 0.1, bright: 1.05, vibrato: 0.003), at, gain);
      sc.put(strings([hz(n + 12)], dur: secs + 0.5, attack: 0.03, hold: secs * legato, release: 0.12, cut: 4200), at, gain * 0.16);
    }
    at += len;
  }
}

/// A closing chord: brass and strings swell, a timpani stroke, a long ring.
void finalChord(Score sc, double at, List<int> chord, int root, {double hold = 1.2, double release = 0.9}) {
  final notes = [for (final n in chord) hz(n)];
  sc.put(brass(notes, dur: hold + 2, attack: 0.03, hold: hold, release: release, bright: 1), at, 0.3);
  sc.put(strings([...notes, hz(chord.last + 12)], dur: hold + 2, attack: 0.03, hold: hold, release: release * 1.1), at, 0.22);
  sc.put(brass([hz(root)], dur: hold + 2, attack: 0.02, hold: hold, release: release, bright: 0.6), at, 0.4);
  sc.put(drum(hz(root + 12), hz(root + 12) * 0.97, decay: math.min(1.2, hold + release * 0.5), stick: 0.3, drop: 0.02), at, 0.8);
  sc.put(sub(hz(root), dur: hold + 1.5, attack: 0.01, decay: math.min(1.2, hold + release * 0.5), fall: 0), at, 0.5);
}

Design anchors() {
  // Anchors Aweigh (Charles A. Zimmermann, 1906): "Anchors aweigh, my boys,
  // anchors aweigh", the first eight bars of the chorus in C, as a quick march.
  final sc = Score(10.5, 272); // half note = 136
  final m = <(int, double)>[(60, 4), (64, 2), (67, 2), (69, 3), (64, 1), (69, 4), (72, 3), (72, 1), (74, 2), (67, 2), (72, 6)]; // ... an-chors a-WEIGH
  // Snare pickup into the downbeat.
  for (var i = 0; i < 4; i++) {
    sc.put(snare(decay: 0.06), 0.25 * i, 0.12 + 0.05 * i);
  }
  const c = [60, 64, 67], g = [59, 62, 67], am = [57, 60, 64], g7 = [59, 62, 65, 67];
  marchBand(sc, [(1, c, 36, 43), (5, g, 43, 38), (9, am, 45, 40), (13, am, 45, 40), (17, c, 36, 43), (21, g7, 43, 38)]);
  melody(sc, m, start: 1);
  finalChord(sc, 25, [60, 64, 67, 72], 36, hold: 1.6);
  return (dry: sc.out, wet: 0.24, size: 0.75, peakDb: -7, tail: 1.5);
}

Design marseillaise() {
  // La Marseillaise (Rouget de Lisle, 1792), in G, as in the flutetunes.com
  // score: "Allons enfants de la Patrie, le jour de gloire est arrivé".
  final sc = Score(7, 168); // the score marks 100; this is a brisk march
  const d = 62, e = 64, fs = 66, g = 67, a = 69, b = 71, c5 = 72, d5 = 74;
  const bar1 = 1.25; // after the pickup "Al-lons en-"
  melody(sc, [
    (d, 0.25), (d, 0.75), (d, 0.25), // Al-lons en-
    (g, 1), (g, 1), (a, 1), (a, 1), // -fants de la Pa-
    (d5, 1.5), (b, 0.5), (g, 0.5), (0, 0.25), (g, 0.25), (b, 0.75), (g, 0.25), // -tri-e, le jour de
    (e, 1), (c5, 2), (a, 0.75), (fs, 0.25), // gloi-re est ar-ri-
  ], gain: 0.55);
  // A snare ruff into the first downbeat.
  for (var i = 0; i < 3; i++) {
    sc.put(snare(decay: 0.05), bar1 - 0.75 + i * 0.25, 0.12 + 0.05 * i);
  }
  const gChord = [62, 67, 71];
  marchBand(sc, [(bar1, gChord, 43, 38), (bar1 + 4, gChord, 43, 38)]);
  void chord(List<int> notes, int bass, double at, double beats) {
    final secs = beats * sc.beat;
    sc.put(strings([for (final n in notes) hz(n)], dur: secs + 0.6, attack: 0.02, hold: secs * 0.85, release: 0.15), at, 0.25);
    sc.put(brass([hz(bass)], dur: secs + 0.6, attack: 0.02, hold: secs * 0.8, release: 0.12, bright: 0.6), at, 0.5);
    sc.put(kick(), at, 0.45);
  }

  // "gloi-re est" over C, "ar-ri-" over D7, then home to G.
  chord([60, 64, 67], 36, bar1 + 8, 3);
  sc.put(snare(), bar1 + 9, 0.22);
  chord([62, 66, 72], 38, bar1 + 11, 1);
  sc.put(snare(), bar1 + 11, 0.3);
  // ar-ri-VÉ: a half note, then let go.
  final last = 2 * sc.beat * 0.9;
  finalChord(sc, bar1 + 12, [62, 67, 71, 74], 31, hold: last, release: 0.35);
  sc.put(brass([hz(g)], dur: 2, attack: 0.025, hold: last, release: 0.3, bright: 1.05), bar1 + 12, 0.55);
  return (dry: sc.out, wet: 0.22, size: 0.72, peakDb: -7, tail: 1.0);
}

/// The four notes of Beethoven's Fifth: da-da-da-DUM, in octaves, the last held.
Design fate(int short, int long) {
  final sc = Score(2.0, 310); // allegro con brio, eighth notes, pressed on
  for (var i = 0; i < 3; i++) {
    for (final o in const [-24, -12, 0]) {
      sc.put(strings([hz(short + o)], dur: 0.5, attack: 0.008, hold: sc.beat * 0.7, release: 0.06, cut: 3000, vibrato: 0), 1.0 + i, o == 0 ? 0.5 : 0.4);
    }
  }
  for (final o in const [-24, -12, 0]) {
    sc.put(strings([hz(long + o)], dur: 1.7, attack: 0.012, hold: 0.62, release: 0.5, cut: 3000), 4, o == 0 ? 0.5 : 0.4);
  }
  sc.put(brass([hz(long - 12)], dur: 1.5, attack: 0.03, hold: 0.55, release: 0.45, bright: 0.8), 4, 0.25);
  sc.put(sub(hz(long - 24), dur: 1.4, attack: 0.01, decay: 0.6, fall: 0), 4, 0.3);
  return (dry: sc.out, wet: 0.3, size: 0.85, peakDb: -10, tail: 1.2);
}

/// Bach's Prelude in C (BWV 846), bars 1-19 and a closing chord: each half bar
/// an arpeggio rising through five notes, on harp, over a soft string bed.
Design prelude() {
  const bars = [
    [60, 64, 67, 72, 76],
    [60, 62, 69, 74, 77],
    [59, 62, 67, 74, 77],
    [60, 64, 67, 72, 76],
    [60, 64, 69, 76, 81],
    [60, 62, 66, 69, 74],
    [59, 62, 67, 74, 79],
    [59, 60, 64, 67, 72],
    [57, 60, 64, 67, 72],
    [50, 57, 62, 66, 72],
    [55, 59, 62, 67, 71],
    [55, 58, 64, 67, 73],
    [53, 57, 62, 69, 74],
    [53, 56, 62, 65, 71],
    [52, 55, 60, 67, 72],
    [52, 53, 57, 60, 65],
    [50, 53, 57, 60, 65],
    [43, 50, 55, 59, 65],
    [48, 52, 55, 60, 64],
  ];
  const bpm = 72.0;
  final sixteenth = 60 / bpm / 4;
  final sc = Score(bars.length * 16 * sixteenth + 9, bpm * 4);
  for (var b = 0; b < bars.length; b++) {
    final n = bars[b];
    final at = b * 16.0;
    for (final half in const [0, 8]) {
      const order = [0, 1, 2, 3, 4, 2, 3, 4];
      for (var k = 0; k < 8; k++) {
        final idx = order[k];
        final f = hz(n[idx]);
        final low = idx < 2;
        sc.put(pluck(f, dur: low ? 3.2 : 1.8, decay: low ? 1.6 : 0.8, bright: 0.45), at + half + k, low ? 0.42 : 0.32 + 0.04 * (idx - 2));
      }
    }
    // The bed: the bass and the top of the chord, swelling under each bar.
    sc.put(strings([hz(n[0]), hz(n[3]), hz(n[4])], dur: 16 * sixteenth + 3, attack: 1.0, hold: 16 * sixteenth - 1.0, release: 1.6, cut: 1500), at, 0.12);
  }
  // A rolled C major chord, left to ring.
  final end = bars.length * 16.0;
  const roll = [36, 48, 55, 60, 64, 67, 72];
  for (var i = 0; i < roll.length; i++) {
    sc.put(pluck(hz(roll[i]), dur: 6, decay: 2.6, bright: 0.45), end + i * 0.6, 0.4);
  }
  sc.put(strings([hz(48), hz(55), hz(64), hz(72)], dur: 8, attack: 1.2, hold: 3, release: 3, cut: 1500), end, 0.16);
  sc.put(bell(hz(84) / 2, dur: 5, decay: 3, strike: 0), end + 4.5, 0.08);
  return (dry: sc.out, wet: 0.32, size: 0.85, peakDb: -9, tail: 3);
}

final sounds = <String, Design Function()>{
  'tick0': () => tick(1080),
  'tick1': () => tick(1150),
  'tick2': () => tick(1225),
  'focus': focus,
  'select': select,
  'back': back,
  'error': error,
  'claim': claim,
  'stockpile': stockpile,
  'produce': produce,
  'gold': gold,
  'iron': iron,
  'coal': coal,
  'timber': timber,
  'horses': horses,
  'build': build,
  'plunder': plunder,
  'weapon': weapon,
  'boat': boat,
  'march': march,
  'trade': trade,
  'offer': offer,
  'attack': attack,
  'conquered': conquered,
  'repelled': repelled,
  'year': year,
  'skipped': skipped,
  'turn': turn,
  'eliminated': eliminated,
  'victory': victory,
  'anchors': anchors,
  'marseillaise': marseillaise,
  'fate': () => fate(67, 63),
  'fate2': () => fate(65, 62),
  'prelude': prelude,
};

/// Played the instant a button is pressed, so kept as WAV (AAC starts ~50 ms late).
const instant = {'tick0', 'tick1', 'tick2', 'focus', 'select', 'back', 'error'};

/// Long pieces kept at half the rate, to keep the app small.
const pcm = {'prelude'};

/// Filtered, then every other sample: half the rate without aliasing.
Stereo halfRate(Stereo s) {
  final l = lowpass(lowpass(s.l, 9500), 9500), r = lowpass(lowpass(s.r, 9500), 9500);
  final out = Stereo(Float64List(l.length ~/ 2), Float64List(r.length ~/ 2));
  for (var i = 0; i < out.l.length; i++) {
    out.l[i] = l[2 * i];
    out.r[i] = r[2 * i];
  }
  return out;
}

void main(List<String> args) {
  final dir = Directory('assets/sounds')..createSync(recursive: true);
  final work = Directory('build/sounds')..createSync(recursive: true);
  for (final e in sounds.entries) {
    if (args.isNotEmpty && !args.contains(e.key)) continue;
    final d = e.value();
    final s = finish(hall(d.dry, wet: d.wet, size: d.size, tail: d.tail), d.peakDb);
    if (instant.contains(e.key)) {
      writeWav('${dir.path}/${e.key}.wav', s);
    } else if (pcm.contains(e.key)) {
      writeWav('${dir.path}/${e.key}.wav', halfRate(s), rate: sr ~/ 2);
    } else {
      // PCM, not AAC: some TVs decode AAC on a DSP that fails and takes all
      // of the TV's sound with it (a MediaTek "Smart TV Pro" on Android 14).
      writeWav('${dir.path}/${e.key}.wav', s);
      writeWav('${work.path}/${e.key}.wav', s);
    }
    stdout.writeln('${e.key.padRight(11)} ${(s.l.length / sr).toStringAsFixed(2)}s');
  }
  if (args.isEmpty || args.contains('ambience')) {
    // WAV so it loops without a gap; at half the rate, as it holds nothing high.
    final a = ambience();
    final half = Stereo(Float64List(a.l.length ~/ 2), Float64List(a.r.length ~/ 2));
    for (var i = 0; i < half.l.length; i++) {
      half.l[i] = (a.l[2 * i] + a.l[2 * i + 1]) / 2;
      half.r[i] = (a.r[2 * i] + a.r[2 * i + 1]) / 2;
    }
    writeWav('${dir.path}/ambience.wav', half, rate: sr ~/ 2);
    stdout.writeln('ambience    32.00s (loop)');
  }
}
