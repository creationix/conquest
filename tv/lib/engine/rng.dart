// Small deterministic PRNG (mulberry32), bit-for-bit the same as the web
// version's, so a seed gives the same map and the same game everywhere.

import 'core_native.dart' if (dart.library.js_interop) 'core_web.dart' as core;

const int _m32 = 0xFFFFFFFF;

/// The low 32 bits of the product, unsigned on both platforms.
int imul(int a, int b) => core.imul(a, b) & _m32;

int hashSeed(String text) {
  var h = 2166136261;
  for (var i = 0; i < text.length; i++) {
    h ^= text.codeUnitAt(i);
    h = imul(h, 16777619);
  }
  return h;
}

class Rng {
  int state;
  Rng(int seed) : state = seed & _m32;

  /// Float in [0, 1).
  double next() {
    var t = state = (state + 0x6d2b79f5) & _m32;
    t = imul(t ^ (t >> 15), t | 1);
    t ^= (t + imul(t ^ (t >> 7), t | 61)) & _m32;
    return ((t ^ (t >> 14)) & _m32) / 4294967296;
  }

  /// Integer in [0, n).
  int nextInt(int n) => (next() * n).floor();

  T pick<T>(List<T> list) => list[nextInt(list.length)];

  List<T> shuffle<T>(List<T> list) {
    for (var i = list.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
    return list;
  }

  bool chance(double p) => next() < p;
}

/// A stable sort (JavaScript's Array.prototype.sort is stable; Dart's is not),
/// so ties break the same way as in the web version.
void sortStable<T>(List<T> list, int Function(T a, T b) compare) {
  if (list.length < 2) return;
  final tmp = List<T>.of(list);
  void merge(int lo, int mid, int hi) {
    var i = lo, j = mid, k = lo;
    while (i < mid && j < hi) {
      tmp[k++] = compare(list[j], list[i]) < 0 ? list[j++] : list[i++];
    }
    while (i < mid) {
      tmp[k++] = list[i++];
    }
    while (j < hi) {
      tmp[k++] = list[j++];
    }
    for (var x = lo; x < hi; x++) {
      list[x] = tmp[x];
    }
  }

  for (var width = 1; width < list.length; width *= 2) {
    for (var lo = 0; lo < list.length - width; lo += 2 * width) {
      final hi = lo + 2 * width < list.length ? lo + 2 * width : list.length;
      merge(lo, lo + width, hi);
    }
  }
}

/// Compare doubles like a JavaScript comparator returning `a - b`.
int cmpNum(num a, num b) => a < b ? -1 : (a > b ? 1 : 0);
