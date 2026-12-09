// Where the map's crosshair stops when moved with arrow keys.
//
// The map is divided into regions: each land, and each body of water (squares
// of water touching edge to edge). Within a region the crosshair runs along the
// straight stretch of it that it is on, to the next stop or the stretch's end;
// from the end, the next press steps over the border. Stops are squares, one
// set for running sideways and one for running up and down, the same in both
// directions. They are as few as can be while no press moves more than a few
// squares and, from any square of a region, the crosshair can still move within
// it to a square that steps straight into each region it must reach: from a
// land, each land and water it touches; from a water, each land on its shore.

import 'dart:typed_data';

import '../engine/map.dart';

const _out = -1 << 30;

class Aim {
  final MapData map;

  /// Per square: its region (a land's id, or -2 - n for the nth body of water).
  final List<int> region;

  /// Per square: a stop when running sideways (h) or up and down (v).
  final List<bool> h, v;

  Aim._(this.map, this.region, this.h, this.v);

  /// Every square a stop: one square per press.
  factory Aim.all(MapData map) => Aim._(map, _regions(map), List.filled(map.cells.length, true), List.filled(map.cells.length, true));

  /// The fewest stops each region needs (over water too, unless [water] is
  /// false: then water moves one square per press). A greedy pass drops, in
  /// [order], every stop a region can do without; then, for regions of at most
  /// [exactUpTo] squares and while the search stays within [budget] sets per
  /// size, every smaller set is tried, and among the sets of the fewest stops
  /// the one that reaches neighbors in the fewest presses wins. No stop is
  /// dropped that would leave more than [maxJump] squares between stops.
  factory Aim.fewest(MapData map, {bool water = true, int? maxJump = 5, int exactUpTo = 80, int budget = 20000, List<int> Function(Aim, List<int>)? order}) {
    final aim = Aim.all(map);
    for (final MapEntry(key: id, value: squares) in aim._squares().entries) {
      if (id < 0 && !water) continue;
      aim._prune(id, squares, water, maxJump, squares.length <= exactUpTo ? budget : 0, order);
    }
    return aim;
  }

  int _at(int x, int y) => x < 0 || y < 0 || x >= map.width || y >= map.height ? _out : region[y * map.width + x];

  /// Where one press of an arrow moves the crosshair from square (x, y).
  (int, int) step(int x, int y, int dx, int dy) {
    final here = _at(x, y);
    final first = _at(x + dx, y + dy);
    if (first == _out) return (x, y);
    if (first != here) return (x + dx, y + dy);
    final stops = dx != 0 ? h : v;
    x += dx;
    y += dy;
    while (!stops[y * map.width + x] && _at(x + dx, y + dy) == here) {
      x += dx;
      y += dy;
    }
    return (x, y);
  }

  /// What region [id] must be able to step into: from a land, each land and
  /// (with [water]) each water it touches; from a water, each land on its shore.
  Set<int> _needs(int id, List<int> squares, bool water) {
    final w = map.width;
    final needs = <int>{};
    for (final i in squares) {
      final x = i % w, y = i ~/ w;
      for (final n in [_at(x + 1, y), _at(x - 1, y), _at(x, y + 1), _at(x, y - 1)]) {
        if (n != id && n != _out && (n >= 0 || (water && id >= 0))) needs.add(n);
      }
    }
    return needs;
  }

  /// Squares inside a stretch (not at either end), as 2i for a sideways stop
  /// and 2i + 1 for an up-and-down one: the only places a stop can be dropped.
  List<int> _candidates(int id, List<int> squares) {
    final w = map.width;
    final candidates = <int>[];
    for (final i in squares) {
      final x = i % w, y = i ~/ w;
      if (_at(x - 1, y) == id && _at(x + 1, y) == id) candidates.add(2 * i);
      if (_at(x, y - 1) == id && _at(x, y + 1) == id) candidates.add(2 * i + 1);
    }
    return candidates;
  }

  /// The squares between the stops (or stretch ends) on either side of
  /// candidate [c], were it not a stop.
  int _gap(int c) {
    final w = map.width, sq = c >> 1, id = region[sq];
    final dx = c.isEven ? 1 : 0, dy = 1 - dx;
    final stops = c.isEven ? h : v;
    var gap = 0;
    for (final s in const [1, -1]) {
      var x = sq % w, y = sq ~/ w;
      while (true) {
        x += s * dx;
        y += s * dy;
        gap++;
        if (stops[y * w + x] || _at(x + s * dx, y + s * dy) != id) break;
      }
    }
    return gap;
  }

  bool _isStop(int c) => (c.isEven ? h : v)[c >> 1];
  void _setStop(int c, bool on) => (c.isEven ? h : v)[c >> 1] = on;

  /// For tools: each region's candidate stops, and whether a region would
  /// still be served with only [keep] of them as stops.
  Map<int, List<int>> get candidatesByRegion => {for (final e in _squares().entries) e.key: _candidates(e.key, e.value)};
  bool servedWith(int id, Iterable<int> keep, {bool water = true, int? maxJump = 5}) {
    final squares = _squares()[id]!;
    final cands = _candidates(id, squares);
    final saved = [for (final c in cands) _isStop(c)];
    for (final c in cands) {
      _setStop(c, false);
    }
    for (final c in keep) {
      _setStop(c, true);
    }
    final ok = (maxJump == null || cands.every((c) => _isStop(c) || _gap(c) <= maxJump)) && _Region(this, id, squares, _needs(id, squares, water)).serves();
    for (var k = 0; k < cands.length; k++) {
      _setStop(cands[k], saved[k]);
    }
    return ok;
  }

  void _prune(int id, List<int> squares, bool water, int? maxJump, int budget, List<int> Function(Aim, List<int>)? order) {
    final candidates = _candidates(id, squares);
    final r = _Region(this, id, squares, _needs(id, squares, water));
    for (final c in order == null ? candidates : order(this, candidates)) {
      if (maxJump != null && _gap(c) > maxJump) continue;
      _setStop(c, false);
      r.refresh(c);
      if (!r.serves()) {
        _setStop(c, true);
        r.refresh(c);
      }
    }
    var best = [
      for (final c in candidates)
        if (_isStop(c)) c,
    ];
    // Every set of each size up to the greedy one's, smallest first.
    void use(Iterable<int> keep) {
      for (final c in candidates) {
        _setStop(c, false);
      }
      for (final c in keep) {
        _setStop(c, true);
      }
      r.build();
    }

    for (var k = 0; k <= best.length && _choose(candidates.length, k) <= budget; k++) {
      List<int>? found;
      int? fewest;
      final pick = <int>[];
      void each(int from) {
        if (pick.length == k) {
          use(pick);
          if (maxJump != null && candidates.any((c) => !_isStop(c) && _gap(c) > maxJump)) return;
          if (!r.serves()) return;
          final cost = r.cost();
          if (fewest == null || cost < fewest!) {
            fewest = cost;
            found = [...pick];
          }
          return;
        }
        for (var i = from; i <= candidates.length - (k - pick.length); i++) {
          pick.add(candidates[i]);
          each(i + 1);
          pick.removeLast();
        }
      }

      each(0);
      if (found != null) {
        best = found!;
        break;
      }
    }
    use(best);
  }

  static int _choose(int n, int k) {
    var r = 1;
    for (var i = 0; i < k; i++) {
      r = r * (n - i) ~/ (i + 1);
    }
    return r;
  }

  /// The squares of each region.
  Map<int, List<int>> _squares() {
    final out = <int, List<int>>{};
    for (var i = 0; i < region.length; i++) {
      out.putIfAbsent(region[i], () => []).add(i);
    }
    return out;
  }

  /// Lands keep their ids; each body of water gets its own, -2 and down.
  static List<int> _regions(MapData map) {
    final w = map.width, hgt = map.height;
    final region = List<int>.from(map.cells);
    var seas = 0;
    for (var i = 0; i < region.length; i++) {
      if (region[i] != -1 || map.cells[i] != -1) continue;
      final id = -2 - seas++;
      final todo = [i];
      region[i] = id;
      while (todo.isNotEmpty) {
        final j = todo.removeLast();
        final x = j % w, y = j ~/ w;
        for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
          if (nx < 0 || ny < 0 || nx >= w || ny >= hgt) continue;
          final k = ny * w + nx;
          if (map.cells[k] == -1 && region[k] == -1) {
            region[k] = id;
            todo.add(k);
          }
        }
      }
    }
    return region;
  }
}

/// One region's move graph, kept up to date as its stops change: for each of
/// its squares and each direction (right, left, down, up), the square the
/// move lands on within the region, or else which needed region it steps into.
class _Region {
  final Aim aim;
  final int id;
  final List<int> squares;
  final Int32List local; // square of the map -> index in [squares], or -1
  final Int32List next, exit; // per move: index within, or -1; needed region's index, or -1
  final Map<int, int> need;

  _Region(this.aim, this.id, this.squares, Set<int> needs)
    : local = Int32List(aim.region.length)..fillRange(0, aim.region.length, -1),
      next = Int32List(squares.length * 4),
      exit = Int32List(squares.length * 4),
      need = {for (final (i, n) in needs.indexed) n: i} {
    for (final (i, sq) in squares.indexed) {
      local[sq] = i;
    }
    build();
  }

  static const _dirs = [(1, 0), (-1, 0), (0, 1), (0, -1)];

  void _move(int u, int d) {
    final w = aim.map.width, sq = squares[u];
    final (dx, dy) = _dirs[d];
    final (nx, ny) = aim.step(sq % w, sq ~/ w, dx, dy);
    final n = ny * w + nx;
    final at = local[n];
    next[u * 4 + d] = at;
    exit[u * 4 + d] = at >= 0 ? -1 : need[aim.region[n]] ?? -1;
  }

  void build() {
    for (var u = 0; u < squares.length; u++) {
      for (var d = 0; d < 4; d++) {
        _move(u, d);
      }
    }
  }

  /// After candidate stop [c] changed: the moves along its stretch.
  void refresh(int c) {
    final w = aim.map.width, sq = c >> 1;
    final step = c.isEven ? 1 : w;
    final first = c.isEven ? 0 : 2;
    var a = sq;
    while (a - step >= 0 && (c.isOdd || (a - step) ~/ w == sq ~/ w) && local[a - step] >= 0) {
      a -= step;
    }
    for (var b = a; b < aim.region.length && (c.isOdd || b ~/ w == sq ~/ w) && local[b] >= 0; b += step) {
      _move(local[b], first);
      _move(local[b], first + 1);
    }
  }

  /// Whether every square can reach a step into each needed region. Every
  /// square's moves lead in the end to a group of squares that all reach each
  /// other and lead nowhere else, so it is enough that each such group steps
  /// into all of them (Tarjan's strongly connected components, without recursion).
  bool serves() {
    final n = squares.length;
    final index = Int32List(n)..fillRange(0, n, -1);
    final low = Int32List(n), group = Int32List(n)..fillRange(0, n, -1);
    final onStack = Uint8List(n), seen = Int32List(need.length)..fillRange(0, need.length, -1);
    final stack = <int>[], work = <int>[];
    var counter = 0, groups = 0;
    for (var root = 0; root < n; root++) {
      if (index[root] >= 0) continue;
      index[root] = low[root] = counter++;
      stack.add(root);
      onStack[root] = 1;
      work
        ..add(root)
        ..add(0);
      while (work.isNotEmpty) {
        final k = work.removeLast(), u = work.removeLast();
        if (k < 4) {
          work
            ..add(u)
            ..add(k + 1);
          final v = next[u * 4 + k];
          if (v < 0) continue;
          if (index[v] < 0) {
            index[v] = low[v] = counter++;
            stack.add(v);
            onStack[v] = 1;
            work
              ..add(v)
              ..add(0);
          } else if (onStack[v] == 1 && index[v] < low[u]) {
            low[u] = index[v];
          }
          continue;
        }
        if (work.isNotEmpty) {
          final p = work[work.length - 2];
          if (low[u] < low[p]) low[p] = low[u];
        }
        if (low[u] != index[u]) continue;
        final g = groups++;
        final start = stack.length;
        var m = start;
        do {
          m--;
          group[stack[m]] = g;
          onStack[stack[m]] = 0;
        } while (stack[m] != u);
        final members = stack.sublist(m);
        stack.length = m;
        // A group whose moves all stay in it must step into every needed region.
        var sink = true, reached = 0;
        for (final x in members) {
          for (var d = 0; d < 4; d++) {
            final v = next[x * 4 + d];
            if (v >= 0 && group[v] != g) sink = false;
            final e = exit[x * 4 + d];
            if (e >= 0 && seen[e] != g) {
              seen[e] = g;
              reached++;
            }
          }
        }
        if (sink && reached < need.length) return false;
      }
    }
    return true;
  }

  /// The presses it takes, summed over every square and each needed region,
  /// to step into it while moving only within the region.
  int cost() {
    final n = squares.length;
    final dist = Int32List(n), got = Int32List(need.length);
    var total = 0;
    for (var start = 0; start < n; start++) {
      dist.fillRange(0, n, -1);
      got.fillRange(0, need.length, 0);
      dist[start] = 0;
      var frontier = [start], reached = 0;
      for (var presses = 1; frontier.isNotEmpty && reached < need.length; presses++) {
        final ahead = <int>[];
        for (final u in frontier) {
          for (var d = 0; d < 4; d++) {
            final e = exit[u * 4 + d];
            if (e >= 0 && got[e] == 0) {
              got[e] = 1;
              reached++;
              total += presses;
            }
            final v = next[u * 4 + d];
            if (v >= 0 && dist[v] < 0) {
              dist[v] = presses;
              ahead.add(v);
            }
          }
        }
        frontier = ahead;
      }
    }
    return total;
  }
}
