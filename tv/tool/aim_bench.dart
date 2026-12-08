// ignore_for_file: avoid_print
// Compares ways of choosing the map crosshair's stops over many generated maps:
// dart run tool/aim_bench.dart [maps per size]

import 'dart:math' as math;

import 'package:conquest_tv/engine/classic.dart';
import 'package:conquest_tv/engine/map.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart' show mapSizes;
import 'package:conquest_tv/ui/aim.dart';

typedef Step = (int, int) Function(int x, int y, int dx, int dy);

/// The earlier local rule: skip only where the land is one square thin.
Step thin(MapData map) => (x, y, dx, dy) {
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < map.width && y < map.height;
  int cell(int x, int y) => map.cells[y * map.width + x];
  if (!inside(x + dx, y + dy)) return (x, y);
  final here = cell(x, y);
  if (here < 0 || cell(x + dx, y + dy) != here) return (x + dx, y + dy);
  final horizontal = dx != 0, sign = dx + dy;
  final pos = horizontal ? x : y;
  int at(int a, int side) {
    final cx = horizontal ? a : x + side, cy = horizontal ? y + side : a;
    return inside(cx, cy) ? cell(cx, cy) : -1;
  }

  var lo = pos, hi = pos;
  while (at(lo - 1, 0) == here) {
    lo--;
  }
  while (at(hi + 1, 0) == here) {
    hi++;
  }
  final stops = <int>{sign > 0 ? hi : lo};
  for (final side in const [-1, 1]) {
    final best = <int, (int, int)>{};
    var a = lo;
    while (a <= hi) {
      final n = at(a, side);
      var e = a;
      while (e + 1 <= hi && at(e + 1, side) == n) {
        e++;
      }
      if (n == here) {
        for (var i = a; i <= e; i++) {
          stops.add(i);
        }
      } else if (n >= 0) {
        final b = best[n];
        if (b == null || e - a > b.$2 - b.$1) best[n] = (a, e);
      }
      a = e + 1;
    }
    for (final (s, e) in best.values) {
      stops.add((s + e) ~/ 2);
    }
  }
  final ahead = stops.where((a) => (a - pos) * sign > 0).toList();
  final next = ahead.reduce((m, a) => (a - pos).abs() < (m - pos).abs() ? a : m);
  return horizontal ? (next, y) : (x, next);
};

/// How far a candidate (2i or 2i+1) is from the nearer end of its stretch.
int depth(MapData map, int c) {
  final i = c >> 1, w = map.width, land = map.cells[i];
  final dx = c.isEven ? 1 : 0, dy = 1 - dx;
  int run(int s) {
    var x = i % w, y = i ~/ w, n = 0;
    while (true) {
      x += s * dx;
      y += s * dy;
      if (x < 0 || y < 0 || x >= w || y >= map.height || map.cells[y * w + x] != land) return n;
      n++;
    }
  }

  return math.min(run(1), run(-1));
}

/// The very first version: run on while still in the same land. Unsafe.
Step runOn(MapData map) => (x, y, dx, dy) {
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < map.width && y < map.height;
  int cell(int x, int y) => map.cells[y * map.width + x];
  if (!inside(x + dx, y + dy)) return (x, y);
  final start = cell(x, y);
  x += dx;
  y += dy;
  if (start >= 0 && cell(x, y) == start) {
    while (inside(x + dx, y + dy) && cell(x + dx, y + dy) == start) {
      x += dx;
      y += dy;
    }
  }
  return (x, y);
};

/// The second version: also stop where something new appears beside. Unsafe.
Step sides(MapData map) => (x, y, dx, dy) {
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < map.width && y < map.height;
  int cell(int x, int y) => map.cells[y * map.width + x];
  (int, int) beside(int x, int y) {
    int at(int x, int y) => inside(x, y) ? cell(x, y) : -2;
    return (at(x + dy, y + dx), at(x - dy, y - dx));
  }

  if (!inside(x + dx, y + dy)) return (x, y);
  final start = cell(x, y);
  x += dx;
  y += dy;
  if (start >= 0 && cell(x, y) == start) {
    while (inside(x + dx, y + dy) && cell(x + dx, y + dy) == start && beside(x + dx, y + dy) == beside(x, y)) {
      x += dx;
      y += dy;
    }
  }
  return (x, y);
};

List<int> Function(List<int>) shuffled(int seed) =>
    (c) => [...c]..shuffle(math.Random(seed));

int middlesFirst(Aim aim, int a, int b) => depth(aim.map, b) - depth(aim.map, a);

final strategies = <String, Step Function(MapData)>{
  'one square': (m) => Aim.all(m).step,
  'fewest, water 1 square': (m) => Aim.fewest(m, water: false).step,
  'no max jump': (m) => Aim.fewest(m, maxJump: null).step,
  'max jump 5': (m) => Aim.fewest(m, maxJump: 5).step,
  'max jump 4': (m) => Aim.fewest(m, maxJump: 4).step,
};

void main(List<String> args) {
  final per = args.isEmpty ? 30 : int.parse(args.first);
  // The game's own sizes and water levels, both kinds of map, and two extremes.
  final maps = <MapData>[fromLegacy('Classic', classicMap)];
  for (var s = 1; s <= per; s++) {
    for (final size in mapSizes.values) {
      for (final land in const [0.40, 0.52, 0.62, 0.72, 0.90]) {
        for (final connected in const [false, true]) {
          maps.add(
            generateMap(
              Rng(s * 7919 + size.width + (land * 100).round()),
              width: size.width,
              height: size.height,
              territories: size.territories,
              land: land,
              connected: connected,
            ),
          );
        }
      }
    }
  }
  print('${maps.length} maps; presses from a square to each region it must reach (avg / worst)');
  for (final MapEntry(key: name, value: make) in strategies.entries) {
    final total = Tally();
    var us = 0, worstUs = 0;
    for (final map in maps) {
      final clock = Stopwatch()..start();
      final step = make(map);
      us += clock.elapsedMicroseconds;
      worstUs = math.max(worstUs, clock.elapsedMicroseconds);
      measure(map, step, total);
    }
    print(
      '${name.padRight(26)} land to land ${total.land};  land to water ${total.landWater};  water to shore ${total.water};'
      ' water squares/press ${(total.waterSquares / total.waterPresses).toStringAsFixed(2)}, longest ${total.longestWaterJump};'
      ' ${(us / maps.length / 1000).toStringAsFixed(1)} ms/map (worst ${(worstUs / 1000).toStringAsFixed(0)}); failing maps: ${total.failingMaps}',
    );
  }
}

class Stat {
  var sum = 0, n = 0, worst = 0;
  void add(int p) {
    sum += p;
    n++;
    worst = math.max(worst, p);
  }

  @override
  String toString() => '${(sum / n).toStringAsFixed(2)} / $worst';
}

class Tally {
  final land = Stat(), landWater = Stat(), water = Stat();
  var failingMaps = 0, longestWaterJump = 0, waterPresses = 0, waterSquares = 0;
}

/// For every square and each region it must reach (from a land: lands and
/// waters it touches; from a water: lands on its shore), the fewest presses
/// to step into it while moving only within its own region.
void measure(MapData map, Step step, Tally tally) {
  final region = Aim.all(map).region;
  final w = map.width;
  int at(int x, int y) => x < 0 || y < 0 || x >= w || y >= map.height ? -1 << 30 : region[y * w + x];
  final needs = <int, Set<int>>{};
  for (var i = 0; i < region.length; i++) {
    final x = i % w, y = i ~/ w, r = region[i];
    for (final n in [at(x + 1, y), at(x - 1, y), at(x, y + 1), at(x, y - 1)]) {
      if (n != r && n != -1 << 30 && (n >= 0 || r >= 0)) needs.putIfAbsent(r, () => {}).add(n);
    }
  }
  var failed = false;
  for (var i = 0; i < region.length; i++) {
    final r = region[i];
    final need = needs[r] ?? {};
    final dist = <int, int>{};
    final seen = <(int, int)>{(i % w, i ~/ w)};
    var frontier = [(i % w, i ~/ w)];
    for (var d = 1; frontier.isNotEmpty && dist.length < need.length; d++) {
      final ahead = <(int, int)>[];
      for (final (x, y) in frontier) {
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          final q = step(x, y, dx, dy);
          final n = at(q.$1, q.$2);
          if (d == 1 && r < 0 && n == r) {
            final jump = (q.$1 - x).abs() + (q.$2 - y).abs();
            tally.longestWaterJump = math.max(tally.longestWaterJump, jump);
            tally.waterPresses++;
            tally.waterSquares += jump;
          }
          if (n == r) {
            if (seen.add(q)) ahead.add(q);
          } else if (need.contains(n)) {
            dist.putIfAbsent(n, () => d);
          }
        }
      }
      frontier = ahead;
    }
    if (dist.length < need.length) failed = true;
    for (final MapEntry(key: n, value: d) in dist.entries) {
      (r < 0
              ? tally.water
              : n < 0
              ? tally.landWater
              : tally.land)
          .add(d);
    }
  }
  if (failed) tally.failingMaps++;
}
