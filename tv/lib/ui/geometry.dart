// Territory outlines: trace the boundary of a set of grid cells into closed
// rectilinear loops, inset them a little so neighbors read as separate shapes,
// and build paths with rounded corners (as in the web version's geometry.ts).

import 'dart:math' as math;
import 'dart:ui';

import '../engine/map.dart';

/// Closed loops of grid-corner points around the given cells (clockwise on screen).
List<List<Offset>> traceLoops(MapData map, bool Function(int cell) owned) {
  final width = map.width, height = map.height;
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < width && y < height && owned(y * width + x);
  // Directed boundary edges keyed by start corner; interior on the right.
  final edges = <int, List<(int, int)>>{};
  int key(int x, int y) => y * (width + 2) + x;
  void add(int ax, int ay, int bx, int by) => edges.putIfAbsent(key(ax, ay), () => []).add((bx, by));
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (!inside(x, y)) continue;
      if (!inside(x, y - 1)) add(x, y, x + 1, y);
      if (!inside(x + 1, y)) add(x + 1, y, x + 1, y + 1);
      if (!inside(x, y + 1)) add(x + 1, y + 1, x, y + 1);
      if (!inside(x - 1, y)) add(x, y + 1, x, y);
    }
  }
  final loops = <List<Offset>>[];
  (int, int)? take(int x, int y, (int, int)? dir) {
    final list = edges[key(x, y)];
    if (list == null || list.isEmpty) return null;
    // At pinch points (two cells touching diagonally) prefer turning right,
    // which keeps diagonal-only contacts as separate lobes.
    var idx = 0;
    if (list.length > 1 && dir != null) {
      idx = list.indexWhere((p) => dir.$1 * (p.$2 - y) - dir.$2 * (p.$1 - x) > 0);
      if (idx < 0) idx = 0;
    }
    final p = list.removeAt(idx);
    if (list.isEmpty) edges.remove(key(x, y));
    return p;
  }

  while (edges.isNotEmpty) {
    final k = edges.keys.first;
    final sx = k % (width + 2), sy = k ~/ (width + 2);
    final loop = [Offset(sx.toDouble(), sy.toDouble())];
    var cx = sx, cy = sy;
    (int, int)? dir;
    for (var guard = 0; guard < 100000; guard++) {
      final next = take(cx, cy, dir);
      if (next == null) break;
      dir = (next.$1 - cx, next.$2 - cy);
      cx = next.$1;
      cy = next.$2;
      if (cx == sx && cy == sy) break;
      loop.add(Offset(cx.toDouble(), cy.toDouble()));
    }
    loops.add(_simplify(loop));
  }
  return loops;
}

double _cross(Offset a, Offset b, Offset c) => (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);

/// Drop collinear points.
List<Offset> _simplify(List<Offset> loop) {
  final n = loop.length;
  return [
    for (var i = 0; i < n; i++)
      if (_cross(loop[(i + n - 1) % n], loop[i], loop[(i + 1) % n]) != 0) loop[i],
  ];
}

Offset _norm(Offset v) {
  final l = v.distance;
  return l == 0 ? v : v / l;
}

/// Inset a rectilinear loop by `d` (in cell units); negative grows it.
List<Offset> inset(List<Offset> loop, double d) {
  final n = loop.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        final a = loop[(i + n - 1) % n], b = loop[i], c = loop[(i + 1) % n];
        final d1 = _norm(b - a), d2 = _norm(c - b);
        return b + Offset(-d1.dy - d2.dy, d1.dx + d2.dx) * d;
      }(),
  ];
}

/// Append a rounded closed loop to a path.
void roundedLoop(Path path, List<Offset> loop, double convexR, double concaveR) {
  final n = loop.length;
  if (n < 3) return;
  Offset mid(Offset p, Offset q) => (p + q) / 2;
  final start = mid(loop[n - 1], loop[0]);
  path.moveTo(start.dx, start.dy);
  for (var i = 0; i < n; i++) {
    final a = loop[(i + n - 1) % n], b = loop[i], c = loop[(i + 1) % n];
    final want = _cross(a, b, c) > 0 ? convexR : concaveR;
    final r = math.min(want, math.min((b - a).distance / 2, (c - b).distance / 2));
    final p1 = b - _norm(b - a) * r;
    final p2 = b + _norm(c - b) * r;
    path.lineTo(p1.dx, p1.dy);
    // A conic with weight √½ is an exact quarter circle.
    path.conicTo(b.dx, b.dy, p2.dx, p2.dy, math.sqrt1_2);
  }
  path.close();
}

class Shape {
  final Path path;

  /// Bounds in cell units.
  final Rect bounds;
  Shape(this.path, this.bounds);
}

Shape territoryShape(MapData map, int id, double gap) {
  final loops = traceLoops(map, (c) => map.cells[c] == id).map((l) => inset(l, gap)).toList();
  final path = Path();
  for (final loop in loops) {
    roundedLoop(path, loop, 0.42, 0.22);
  }
  return Shape(path, path.getBounds());
}

/// Land outline (all territories merged), for coast glow and shadows.
Path landPath(MapData map, double grow) {
  final path = Path();
  for (final loop in traceLoops(map, (c) => map.cells[c] >= 0)) {
    roundedLoop(path, inset(loop, -grow), 0.6 + grow, 0.3);
  }
  return path;
}
