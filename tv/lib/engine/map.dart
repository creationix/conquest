// Grid maps: every cell is either water (-1) or belongs to one territory.
// Territories touching edge-to-edge are neighbors. Water cells that touch each
// other form seas; a territory touching a sea is coastal on that sea.

import 'dart:math' as math;

import 'core_native.dart' if (dart.library.js_interop) 'core_web.dart' as core;
import 'rng.dart';

class MapData {
  final String name;
  final int width;
  final int height;

  /// Row-major territory id per cell, -1 for water.
  final List<int> cells;
  const MapData({required this.name, required this.width, required this.height, required this.cells});

  Map<String, Object?> toJson() => {'name': name, 'width': width, 'height': height, 'cells': cells};
  factory MapData.fromJson(Map<String, dynamic> j) =>
      MapData(name: j['name'] as String, width: j['width'] as int, height: j['height'] as int, cells: List<int>.from(j['cells'] as List));
}

class Territory {
  final int id;
  final List<int> cells = [];

  /// Cell used to anchor labels and icons (the most "interior" cell).
  int anchor = -1;

  /// Interior cells, ordered by preference, for placing icons.
  List<int> slots = [];
  List<int> neighbors = [];

  /// Ids of seas this territory touches.
  List<int> seas = [];

  /// Water cells next to this territory, per sea (boat berths).
  final Map<int, List<int>> coast = {};
  Territory(this.id);
}

class Sea {
  final int id;
  final List<int> cells = [];

  /// Territories touching this sea.
  List<int> coast = [];
  Sea(this.id);
}

class MapInfo {
  final MapData data;
  final List<Territory> territories;
  final List<Sea> seas;
  MapInfo(this.data, this.territories, this.seas);
}

final _cache = Expando<MapInfo>();

(int, int) cellXY(MapData map, int cell) => (cell % map.width, cell ~/ map.width);

List<int> _around(MapData map, int cell) {
  final width = map.width, height = map.height;
  final x = cell % width;
  final y = cell ~/ width;
  return [if (x > 0) cell - 1, if (x < width - 1) cell + 1, if (y > 0) cell - width, if (y < height - 1) cell + width];
}

/// JavaScript's Math.round.
int jsRound(double x) => (x + 0.5).floor();

/// Derive adjacency, seas and icon slots. Cached per MapData object.
MapInfo analyze(MapData map) {
  final hit = _cache[map];
  if (hit != null) return hit;
  var count = 0;
  for (final id in map.cells) {
    if (id + 1 > count) count = id + 1;
  }
  final territories = [for (var id = 0; id < count; id++) Territory(id)];
  for (var cell = 0; cell < map.cells.length; cell++) {
    final id = map.cells[cell];
    if (id >= 0) territories[id].cells.add(cell);
  }

  // Seas: 4-connected water components.
  final seaOf = List<int>.filled(map.cells.length, -1);
  final seas = <Sea>[];
  for (var start = 0; start < map.cells.length; start++) {
    if (map.cells[start] != -1 || seaOf[start] != -1) continue;
    final sea = Sea(seas.length);
    final stack = [start];
    seaOf[start] = sea.id;
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      sea.cells.add(c);
      for (final n in _around(map, c)) {
        if (map.cells[n] == -1 && seaOf[n] == -1) {
          seaOf[n] = sea.id;
          stack.add(n);
        }
      }
    }
    seas.add(sea);
  }

  final neighborSets = [for (final _ in territories) <int>{}];
  final seaSets = [for (final _ in territories) <int>{}];
  final coastSets = [for (final _ in seas) <int>{}];
  for (var cell = 0; cell < map.cells.length; cell++) {
    final id = map.cells[cell];
    if (id < 0) continue;
    for (final n in _around(map, cell)) {
      final other = map.cells[n];
      if (other == -1) {
        seaSets[id].add(seaOf[n]);
        coastSets[seaOf[n]].add(id);
        final berths = territories[id].coast.putIfAbsent(seaOf[n], () => []);
        if (!berths.contains(n)) berths.add(n);
      } else if (other != id) {
        neighborSets[id].add(other);
      }
    }
  }
  for (final t in territories) {
    t.neighbors = neighborSets[t.id].toList()..sort();
    t.seas = seaSets[t.id].toList()..sort();
  }
  for (final s in seas) {
    s.coast = coastSets[s.id].toList()..sort();
  }

  // Interior distance: BFS from every cell that is not inside its territory.
  final depth = List<int>.filled(map.cells.length, 0);
  final queue = <int>[];
  for (var cell = 0; cell < map.cells.length; cell++) {
    final id = map.cells[cell];
    if (id < 0) continue;
    final ns = _around(map, cell);
    if (ns.length < 4 || ns.any((n) => map.cells[n] != id)) {
      depth[cell] = 1;
      queue.add(cell);
    }
  }
  for (var qi = 0; qi < queue.length; qi++) {
    final c = queue[qi];
    for (final n in _around(map, c)) {
      if (map.cells[n] == map.cells[c] && depth[n] == 0) {
        depth[n] = depth[c] + 1;
        queue.add(n);
      }
    }
  }
  for (final t in territories) {
    // Prefer deep cells close to the territory's centroid.
    var cx = 0.0, cy = 0.0;
    for (final c in t.cells) {
      final (x, y) = cellXY(map, c);
      cx += x;
      cy += y;
    }
    final n = t.cells.isEmpty ? 1 : t.cells.length;
    cx /= n;
    cy /= n;
    double score(int c) {
      final (x, y) = cellXY(map, c);
      final dx = x - cx, dy = y - cy;
      return depth[c] * 2 - math.sqrt(dx * dx + dy * dy) * 0.35;
    }

    final ranked = List<int>.of(t.cells);
    sortStable<int>(ranked, (a, b) {
      final d = cmpNum(score(b), score(a));
      return d != 0 ? d : a - b;
    });
    t.anchor = ranked.isEmpty ? -1 : ranked[0];
    t.slots = ranked;
  }

  final info = MapInfo(map, territories, seas);
  _cache[map] = info;
  return info;
}

/// Territories reachable by sea from `id` (sharing at least one sea).
List<int> seaNeighbors(MapInfo info, int id) {
  final out = <int>{};
  for (final s in info.territories[id].seas) {
    for (final t in info.seas[s].coast) {
      if (t != id) out.add(t);
    }
  }
  return out.toList()..sort();
}

// ---------------------------------------------------------------------------
// Random map generation

/// Smooth value noise for coastlines.
List<double> _noiseField(Rng rng, int width, int height, int scale) {
  final gw = (width / scale).ceil() + 2;
  final gh = (height / scale).ceil() + 2;
  final grid = [for (var i = 0; i < gw * gh; i++) rng.next()];
  double smooth(double t) => t * t * (3 - 2 * t);
  final out = <double>[];
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final fx = x / scale;
      final fy = y / scale;
      final ix = fx.floor();
      final iy = fy.floor();
      final tx = smooth(fx - ix);
      final ty = smooth(fy - iy);
      final a = grid[iy * gw + ix];
      final b = grid[iy * gw + ix + 1];
      final c = grid[(iy + 1) * gw + ix];
      final d = grid[(iy + 1) * gw + ix + 1];
      out.add(a + (b - a) * tx + (c - a) * ty + (a - b - c + d) * tx * ty);
    }
  }
  return out;
}

MapData generateMap(Rng rng, {int width = 36, int height = 24, int territories = 36, double land = 0.66, bool connected = false, String name = 'Random'}) {
  for (var attempt = 0; attempt < 40; attempt++) {
    final map = _tryGenerate(rng, width, height, territories, land, name, connected);
    if (map != null) return map;
  }
  throw StateError('Could not generate a map');
}

(List<int>, List<List<int>>) _components(MapData map, List<bool> land) {
  final comp = List<int>.filled(land.length, -1);
  final comps = <List<int>>[];
  for (var s = 0; s < land.length; s++) {
    if (!land[s] || comp[s] != -1) continue;
    final cells = <int>[];
    final stack = [s];
    comp[s] = comps.length;
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      cells.add(c);
      for (final n in _around(map, c)) {
        if (land[n] && comp[n] == -1) {
          comp[n] = comps.length;
          stack.add(n);
        }
      }
    }
    comps.add(cells);
  }
  return (comp, comps);
}

/// Paint a two-cell-wide L-shaped land bridge between the closest cells of a and b.
void _bridge(MapData map, List<bool> land, List<int> a, List<int> b) {
  var best = map.width + map.height; // Above every Manhattan distance, including on JS.
  var pa = a[0];
  var pb = b[0];
  for (final ca in a) {
    final (ax, ay) = cellXY(map, ca);
    for (final cb in b) {
      final (bx, by) = cellXY(map, cb);
      final d = (ax - bx).abs() + (ay - by).abs();
      if (d < best) {
        best = d;
        pa = ca;
        pb = cb;
      }
    }
  }
  var (x, y) = cellXY(map, pa);
  final (tx, ty) = cellXY(map, pb);
  void paint(int px, int py) {
    for (final (dx, dy) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
      final qx = math.min(map.width - 2, math.max(1, px + dx));
      final qy = math.min(map.height - 2, math.max(1, py + dy));
      land[qy * map.width + qx] = true;
    }
  }

  while (x != tx) {
    paint(x, y);
    x += (tx - x).sign;
  }
  while (y != ty) {
    paint(x, y);
    y += (ty - y).sign;
  }
  paint(x, y);
}

MapData? _tryGenerate(Rng rng, int width, int height, int target, double landFraction, String name, bool connected) {
  final size = width * height;
  final coarse = _noiseField(rng, width, height, 7);
  final fine = _noiseField(rng, width, height, 3);
  final field = <double>[];
  for (var i = 0; i < size; i++) {
    final x = i % width;
    final y = i ~/ width;
    // Fade toward the edges so the world reads as continents in an ocean.
    final ex = math.min(x + 0.5, width - x - 0.5) / (width / 2);
    final ey = math.min(y + 0.5, height - y - 0.5) / (height / 2);
    final edge = math.min(1.0, math.min(ex, ey) * 3.2);
    field.add((coarse[i] * 0.72 + fine[i] * 0.28) * (0.45 + 0.55 * edge));
  }
  final sorted = List<double>.of(field)..sort((a, b) => cmpNum(b, a));
  final threshold = sorted[(size * landFraction).floor()];
  final land = [for (final v in field) v > threshold];
  // Keep the outer ring as water, so every coast has open sea.
  for (var i = 0; i < size; i++) {
    final x = i % width;
    final y = i ~/ width;
    if (x == 0 || y == 0 || x == width - 1 || y == height - 1) land[i] = false;
  }
  final map = MapData(name: name, width: width, height: height, cells: List<int>.filled(size, -1));

  // Land components; drop tiny specks, keep everything else. Without boats
  // (levels 1 and 2) every territory must be reachable over land, so islands
  // get joined to the main continent with narrow land bridges.
  const minSize = 6;
  var comp = <int>[];
  var comps = <List<int>>[];
  for (var pass = 0; pass < 30; pass++) {
    (comp, comps) = _components(map, land);
    for (final cells in comps) {
      if (cells.length < minSize) {
        for (final c in cells) {
          land[c] = false;
        }
      }
    }
    (comp, comps) = _components(map, land);
    if (!connected || comps.length <= 1) break;
    sortStable<List<int>>(comps, (a, b) => b.length - a.length);
    _bridge(map, land, comps[0], comps[1]);
  }
  if (connected && comps.length > 1) return null;
  final kept = comps.where((c) => c.length >= minSize).toList();
  final totalLand = kept.fold<int>(0, (n, c) => n + c.length);
  if (kept.isEmpty || totalLand < target * 6) return null;

  // Allocate territory seeds to components in proportion to their size.
  final avg = totalLand / target;
  final seeds = <int>[];
  for (final cells in kept) {
    final n = math.max(1, jsRound(cells.length / avg));
    // One Encantis call per connected component. The selected cells
    // follow the input cells in the shared buffer.
    final w = core.words;
    final out = 32 + cells.length;
    if (out + n > w.length) throw RangeError('Map component too large');
    w[0] = cells.length;
    w[1] = width;
    w[2] = n;
    w[9] = rng.state;
    w.setAll(32, cells);
    core.spread();
    seeds.addAll(w.getRange(out, out + n));
    rng.state = w[9].toUnsigned(32);
  }
  if ((seeds.length - target).abs() > math.max(3, target * 0.15)) return null;

  // Grow territories with a randomized, size-balanced frontier.
  final owner = List<int>.filled(size, -1);
  final sizes = List<int>.filled(seeds.length, 1);
  final frontiers = <List<int>>[];
  for (var id = 0; id < seeds.length; id++) {
    owner[seeds[id]] = id;
    frontiers.add([seeds[id]]);
  }
  var remaining = totalLand - seeds.length;
  final keptComp = {for (final cells in kept) comp[cells[0]]};
  final landOk = [for (var c = 0; c < size; c++) land[c] && keptComp.contains(comp[c])];
  var guard = 0;
  while (remaining > 0 && guard++ < size * 50) {
    // Pick the smallest territory that can still grow, with some randomness.
    var pick = -1;
    var pickScore = double.infinity;
    for (var id = 0; id < seeds.length; id++) {
      if (frontiers[id].isEmpty) continue;
      final score = sizes[id] + rng.next() * 3;
      if (score < pickScore) {
        pickScore = score;
        pick = id;
      }
    }
    if (pick < 0) break;
    final frontier = frontiers[pick];
    final fi = rng.nextInt(frontier.length);
    final from = frontier[fi];
    final options = _around(map, from).where((n) => landOk[n] && owner[n] == -1).toList();
    if (options.isEmpty) {
      frontier.removeAt(fi);
      continue;
    }
    final next = rng.pick(options);
    owner[next] = pick;
    sizes[pick]++;
    frontier.add(next);
    remaining--;
  }
  for (var c = 0; c < size; c++) {
    map.cells[c] = landOk[c] ? owner[c] : -1;
  }
  for (var c = 0; c < size; c++) {
    if (landOk[c] && map.cells[c] == -1) return null;
  }
  // Reject maps with slivers that are too small to hold icons.
  if (sizes.any((s) => s < 5)) return null;
  final info = analyze(map);
  // Every territory needs at least one way to reach someone else.
  if (info.territories.any((t) => t.neighbors.isEmpty && seaNeighbors(info, t.id).isEmpty)) return null;
  return map;
}

/// Convert the legacy hand-made map format ([x, y, mask] per country).
MapData fromLegacy(String name, List<List<Object>> list) {
  var width = 0;
  var height = 0;
  for (final e in list) {
    final x = e[0] as int, y = e[1] as int, grid = e[2] as List;
    height = math.max(height, y + grid.length);
    for (final row in grid) {
      width = math.max(width, x + (row as List).length);
    }
  }
  // Pad with a ring of sea.
  width += 2;
  height += 2;
  final cells = List<int>.filled(width * height, -1);
  for (var id = 0; id < list.length; id++) {
    final x = list[id][0] as int, y = list[id][1] as int, grid = list[id][2] as List;
    for (var dy = 0; dy < grid.length; dy++) {
      final row = grid[dy] as List;
      for (var dx = 0; dx < row.length; dx++) {
        if (row[dx] != 0) cells[(y + dy + 1) * width + (x + dx + 1)] = id;
      }
    }
  }
  return MapData(name: name, width: width, height: height, cells: cells);
}
