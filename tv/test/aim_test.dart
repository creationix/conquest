// The map crosshair's arrow steps: as few stops as each land or water needs,
// no jump over 5 squares, the same both ways, and from any square, a straight
// step into each land (and, from a land, each water) it touches.

import 'package:conquest_tv/engine/classic.dart';
import 'package:conquest_tv/engine/map.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart' show mapSizes;
import 'package:conquest_tv/ui/aim.dart';
import 'package:flutter_test/flutter_test.dart';

/// The squares a run of sideways presses stops on within one land, from (x, y).
List<int> stopsAlong(Aim aim, int x, int y, int dx) {
  final map = aim.map;
  final out = <int>[];
  final land = aim.region[y * map.width + x];
  while (true) {
    final (nx, _) = aim.step(x, y, dx, 0);
    if (nx == x || aim.region[y * map.width + nx] != land) return out;
    out.add(nx);
    x = nx;
  }
}

void main() {
  test('a long strip stops where it must turn into each land touching it', () {
    // Row 0: four lands above the strip; row 1: the strip (land 9).
    final top = [1, 1, 2, 2, 2, 3, 3, 4, 4, 4];
    final aim = Aim.fewest(MapData(name: 't', width: 10, height: 2, cells: [...top, ...List.filled(10, 9)]));
    // The ends serve lands 1 and 4; one stop under each of lands 2 and 3.
    final right = stopsAlong(aim, 0, 1, 1);
    expect(right.length, 3);
    expect(right.last, 9);
    expect([0, ...right.take(2)].map((x) => top[x]), [1, 2, 3]);
    expect(stopsAlong(aim, 9, 1, -1), [...right.reversed.skip(1), 0]);
  });

  test('on many maps, from any square, each region steps straight into all it must reach, and stops are the same both ways', () {
    final maps = [fromLegacy('Classic', classicMap)];
    for (var s = 1; s <= 12; s++) {
      for (final size in mapSizes.values) {
        for (final land in const [0.40, 0.52, 0.62, 0.72, 0.90]) {
          maps.add(
            generateMap(
              Rng(s * 7919 + size.width + (land * 100).round()),
              width: size.width,
              height: size.height,
              territories: size.territories,
              land: land,
              connected: s.isEven,
            ),
          );
        }
      }
    }
    for (final (i, map) in maps.indexed) {
      final aim = Aim.fewest(map);
      // Regions: each land, and each body of water.
      int at((int, int) p) => aim.region[p.$2 * map.width + p.$1];
      // What each region must reach: from a land, the lands and waters it
      // touches; from a water, the lands on its shore.
      final needs = <int, Set<int>>{};
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          for (final (nx, ny) in [(x + 1, y), (x, y + 1)]) {
            if (nx >= map.width || ny >= map.height) continue;
            final c = at((x, y)), n = at((nx, ny));
            if (n == c) continue;
            if (n >= 0) needs.putIfAbsent(c, () => {}).add(n);
            if (c >= 0) needs.putIfAbsent(n, () => {}).add(c);
          }
        }
      }
      // From every square (a mouse can leave the crosshair anywhere).
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          final land = at((x, y));
          final inside = <(int, int)>{};
          final next = <int>{};
          final todo = [(x, y)];
          while (todo.isNotEmpty) {
            final p = todo.removeLast();
            if (!inside.add(p)) continue;
            for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
              final q = aim.step(p.$1, p.$2, dx, dy);
              expect((q.$1 - p.$1).abs() + (q.$2 - p.$2).abs(), lessThanOrEqualTo(5), reason: 'map #$i: a jump from $p');
              if (at(q) == land) {
                todo.add(q);
              } else {
                next.add(at(q));
              }
            }
          }
          expect((needs[land] ?? {}).difference(next), isEmpty, reason: 'map #$i: region $land from ($x, $y)');
          // Entering a row from its left end and from its right end stops on the same squares.
          final leftEnd = x == 0 || aim.region[y * map.width + x - 1] != land;
          if (leftEnd) {
            final right = stopsAlong(aim, x, y, 1);
            final end = right.isEmpty ? x : right.last;
            expect({end, ...stopsAlong(aim, end, y, -1)}, {x, ...right}, reason: 'map #$i row $y from $x');
          }
        }
      }
    }
  });
}
