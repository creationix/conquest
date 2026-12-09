// "Deal randomly" that is fair rather than purely random.
//
// Players draft territories in snake order (1-2-3, 3-2-1, ...). Starting
// lands are spread far apart. Each later pick prefers:
//   - resources that keep everyone's share even (each resource kind, and
//     barren land too, is split as evenly as the map allows);
//   - land touching the player's own, so realms grow as connected regions.
// A little randomness keeps every deal different.

import 'dart:math' as math;

import 'map.dart';
import 'rng.dart';

/// Returns the owner (player id) of each territory, -1 for leftovers.
List<int> smartDeal(MapInfo info, List<String?> sites, List<int> order, Rng rng) {
  final n = info.territories.length;
  final players = order.length;
  final each = n ~/ players;
  final owner = List<int>.filled(n, -1);
  final sea = [for (final t in info.territories) seaNeighbors(info, t.id)];

  // Hop distance between territories, across land or water.
  final dist = <List<double>>[];
  for (var a = 0; a < n; a++) {
    final d = List<double>.filled(n, double.infinity);
    d[a] = 0;
    final queue = [a];
    for (var qi = 0; qi < queue.length; qi++) {
      final x = queue[qi];
      for (final y in [...info.territories[x].neighbors, ...sea[x]]) {
        if (d[y] == double.infinity) {
          d[y] = d[x] + 1;
          queue.add(y);
        }
      }
    }
    dist.add(d);
  }

  // Fair shares: how many of each kind every player should end up with.
  String kindOf(int t) => sites[t] ?? 'none';
  final total = <String, int>{};
  for (var t = 0; t < n; t++) {
    total[kindOf(t)] = (total[kindOf(t)] ?? 0) + 1;
  }
  final totalSites = sites.where((x) => x != null).length;
  final have = [for (final _ in order) <String, int>{}];
  final sitesHave = List<int>.filled(players, 0);
  final lands = [for (final _ in order) <int>[]];

  void take(int i, int t) {
    owner[t] = order[i];
    lands[i].add(t);
    final k = kindOf(t);
    have[i][k] = (have[i][k] ?? 0) + 1;
    if (k != 'none') sitesHave[i]++;
  }

  double score(int i, int t) {
    var v = rng.next() * 1.2;
    // Keep each kind of land, and resource sites overall, evenly split.
    final k = kindOf(t);
    final share = (total[k] ?? 0) / players;
    final got = have[i][k] ?? 0;
    v += got + 1 <= share.ceil() ? 4 * (share - got) : -6;
    if (k != 'none') v += sitesHave[i] + 1 <= (totalSites / players).ceil() ? 1 : -5;
    // Grow connected realms: touch your own land, ideally on several sides.
    if (lands[i].isNotEmpty) {
      final touching = info.territories[t].neighbors.where((x) => owner[x] == order[i]).length;
      final byWater = sea[t].any((x) => owner[x] == order[i]);
      final near = lands[i].map((x) => dist[x][t]).reduce(math.min);
      v += touching * 2.5 + (touching > 0 ? 3 : (byWater ? 1 : -2 * near));
      // Stay away from other players' cores, so realms do not interleave.
      for (var j = 0; j < players; j++) {
        if (j != i && info.territories[t].neighbors.any((x) => owner[x] == order[j])) v -= 0.6;
      }
    }
    return v;
  }

  // Starting lands: as far from each other as possible.
  final starts = <int>[];
  for (var i = 0; i < players; i++) {
    var best = -1;
    var bestV = double.negativeInfinity;
    for (var t = 0; t < n; t++) {
      if (owner[t] >= 0) continue;
      final far = starts.isEmpty ? 0.0 : starts.map((x) => dist[x][t]).reduce(math.min);
      // Prefer well-connected land (not a lonely islet) and a fair first resource.
      final v = (far == double.infinity ? 0 : far) * 3 + math.min(info.territories[t].neighbors.length, 4) + score(i, t);
      if (v > bestV) {
        bestV = v;
        best = t;
      }
    }
    starts.add(best);
    take(i, best);
  }

  // Snake draft for the rest.
  for (var round = 1; round < each; round++) {
    final seq = [for (var i = 0; i < players; i++) i];
    for (final i in round.isOdd ? seq.reversed : seq) {
      var best = -1;
      var bestV = double.negativeInfinity;
      for (var t = 0; t < n; t++) {
        if (owner[t] >= 0) continue;
        final v = score(i, t);
        if (v > bestV) {
          bestV = v;
          best = t;
        }
      }
      if (best >= 0) take(i, best);
    }
  }
  _polish(info, owner, kindOf, total, totalSites, order, rng);
  return owner;
}

/// Hill-climb with swaps between players: accept a swap only when it makes the
/// resource split fairer or the realms more connected, never worse overall.
void _polish(MapInfo info, List<int> owner, String Function(int) kindOf, Map<String, int> total, int totalSites, List<int> order, Rng rng) {
  final players = order.length;
  final kinds = total.keys.toList();
  double sq(double x) => x * x;
  double cost() {
    var c = 0.0;
    for (final p in order) {
      final mine = <int>[];
      for (var t = 0; t < owner.length; t++) {
        if (owner[t] == p) mine.add(t);
      }
      // Fairness: distance from an even share of every kind and of sites overall.
      for (final k in kinds) {
        final got = mine.where((t) => kindOf(t) == k).length;
        final share = total[k]! / players;
        c += 6 * sq(math.max(0, (got - share).abs() - 0.5));
      }
      final sites = mine.where((t) => kindOf(t) != 'none').length;
      c += 6 * sq(math.max(0, (sites - totalSites / players).abs() - 0.5));
      // Shape: few separate regions, no stray lands.
      final seen = <int>{};
      for (final t in mine) {
        if (!info.territories[t].neighbors.any((x) => owner[x] == p)) c += 2;
        if (seen.contains(t)) continue;
        c += 3;
        final stack = [t];
        seen.add(t);
        while (stack.isNotEmpty) {
          final x = stack.removeLast();
          for (final y in info.territories[x].neighbors) {
            if (owner[y] == p && !seen.contains(y)) {
              seen.add(y);
              stack.add(y);
            }
          }
        }
      }
    }
    return c;
  }

  final dealt = [
    for (var t = 0; t < owner.length; t++)
      if (owner[t] >= 0) t,
  ];
  var current = cost();
  for (var tries = 0; tries < 1500 && current > 0; tries++) {
    final a = dealt[rng.nextInt(dealt.length)];
    // Swap with a land of another player, preferring a neighbor (keeps borders tidy).
    final near = info.territories[a].neighbors.where((x) => owner[x] >= 0 && owner[x] != owner[a]).toList();
    final b = near.isNotEmpty && rng.chance(0.7) ? rng.pick(near) : dealt[rng.nextInt(dealt.length)];
    if (owner[a] == owner[b] || (kindOf(a) == kindOf(b) && rng.chance(0.5))) continue;
    var tmp = owner[a];
    owner[a] = owner[b];
    owner[b] = tmp;
    final next = cost();
    if (next <= current) {
      current = next;
    } else {
      tmp = owner[a];
      owner[a] = owner[b];
      owner[b] = tmp;
    }
  }
}
