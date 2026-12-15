// Offline experiments only. No training code is imported by the app.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

import 'campaigns.dart' as arena;

// Entries follow the candidate feature vector below. The expanded inputs
// have no starting weight until the model is extended at a checkpoint.
const inputs = <(String, double?, double)>[
  // Feature, starting weight, perturbation scale.
  ('gold', 7, 1.5),
  ('pasture', 4, 1),
  ('timber', 3, 1),
  ('ore', 4, 1),
  ('friendly', 2, 0.6),
  ('opposed', -0.5, 0.5),
  ('open', 0.3, 0.35),
  ('cluster', 0, 1),
  ('neighborGoods', 0.5, 0.45),
  ('openGold', 0, 0.8),
  ('seaReach', 0, 0.7),
  ('firstPort', 0, 1),
  ('missingGood', 0, 1),
  ('blocked', 0, 1),
  ('duelBorder', 1, 0.5),
  ('highBorder', 0, 0.5),
  ('domPort', 0, 0.7),
  ('domCluster', 0, 1),
  ('oreBalance', null, 2),
  ('orePair', null, 2),
  ('sameOre', null, 1),
  ('oreNeighbor', null, 1),
  ('pastureNeighbor', null, 1),
  ('firstGold', null, 1.5),
  ('basicGold', null, 1.5),
  ('basicPasture', null, 1.5),
  ('highPasture', null, 1.5),
  ('highOre', null, 1.5),
  ('domPasture', null, 1.5),
  ('domOre', null, 1.5),
  ('domGold', null, 1.5),
  ('cityTimber', null, 1.5),
  ('duelOpen', null, 0.5),
  ('safePocket', null, 1),
];
final features = [for (final entry in inputs) entry.$1];
final allNames = [...features, 'nextPick', 'meanReply'];
const previewStart = [0.65, -0.35];
final initial = [
  for (final entry in inputs)
    if (entry.$2 != null) entry.$2!,
];
final scale = [for (final entry in inputs) entry.$3];

// Features are relative to the acting lord. No seed, color or absolute
// map coordinates. Legal candidates share one small linear scoring model.
int ore(String? site) => site == 'iron'
    ? 1
    : site == 'coal'
    ? -1
    : 0;

typedef Pick = ({int id, double score});

// Use the same trained scorer for our pick and each projected reply.
// Keep only the strongest few options, breaking ties in map order.
List<Pick> rank(GameState s, int p, List<double> weights, int width) {
  final picks = <Pick>[];
  final map = info(s);
  final mine = territoriesOf(s, p);
  final sites = mine.map((i) => s.territories[i].site).toSet();
  final expanded = weights.length > initial.length;
  final oreBalance = expanded ? mine.fold<int>(0, (v, t) => v + ore(s.territories[t].site)) : 0;
  final water = s.settings.level >= 3;
  final hasPort = water && mine.any((i) => map.territories[i].seas.isNotEmpty);
  for (final land in map.territories) {
    final t = s.territories[land.id];
    if (t.owner != -1) continue;
    var friends = 0, rivals = 0, open = 0, nearby = 0, gold = 0, oreNeighbors = 0, pastures = 0;
    for (final n in land.neighbors) {
      final q = s.territories[n];
      if (q.owner == p) {
        friends++;
      } else if (q.owner >= 0) {
        rivals++;
      } else {
        open++;
        if (q.site == 'gold') gold++;
      }
      if (q.site != null) nearby++;
      if (expanded && q.owner < 0) {
        if (ore(q.site) != 0) oreNeighbors++;
        if (q.site == 'horses') pastures++;
      }
    }
    final port = water && land.seas.isNotEmpty;
    final reach = port ? land.seas.fold<int>(0, (n, i) => math.max(n, map.seas[i].coast.length)) : 0;
    final site = t.site;
    final goods = s.settings.level >= 2;
    final x = <num>[
      site == 'gold' ? 1 : 0,
      site == 'horses' ? 1 : 0,
      goods && site == 'timber' ? 1 : 0,
      goods && (site == 'iron' || site == 'coal') ? 1 : 0,
      friends,
      rivals,
      open,
      friends >= 2 ? 1 : 0,
      nearby,
      gold,
      reach / s.territories.length,
      port && !hasPort ? 1 : 0,
      goods && site != null && !sites.contains(site) ? 1 : 0,
      rivals > friends + 1 ? 1 : 0,
      s.players.length == 2 ? rivals : 0,
      s.settings.chance == 'high' ? rivals : 0,
      s.settings.domination && port ? 1 : 0,
      s.settings.domination && friends >= 2 ? 1 : 0,
    ];
    if (expanded) {
      final metal = goods ? ore(site) : 0;
      final high = s.settings.chance == 'high', dom = s.settings.domination;
      x.addAll([
        metal * oreBalance < 0 ? 1 : 0,
        metal != 0 && sites.contains(metal == 1 ? 'coal' : 'iron') ? 1 : 0,
        metal != 0 && sites.contains(site) ? 1 : 0,
        goods ? oreNeighbors : 0,
        pastures,
        site == 'gold' && !sites.contains('gold') ? 1 : 0,
        !goods && site == 'gold' ? 1 : 0,
        !goods && site == 'horses' ? 1 : 0,
        high && site == 'horses' ? 1 : 0,
        high && metal != 0 ? 1 : 0,
        dom && site == 'horses' ? 1 : 0,
        dom && metal != 0 ? 1 : 0,
        dom && site == 'gold' ? 1 : 0,
        !dom && goods && site == 'timber' ? 1 : 0,
        s.players.length == 2 ? open : 0,
        rivals == 0 && friends > 0 ? 1 : 0,
      ]);
    }
    assert(x.length == weights.length || weights.length == allNames.length);
    var v = 0.0;
    for (var j = 0; j < x.length; j++) {
      v += weights[j] * x[j];
    }
    if (picks.length == width && v <= picks.last.score) continue;
    var k = picks.length;
    while (k > 0 && picks[k - 1].score < v) {
      k--;
    }
    picks.insert(k, (id: land.id, score: v));
    if (picks.length > width) picks.removeLast();
  }
  return picks;
}

// Three possible futures, each following one likely response per rival.
// Apply the actual draft rules to copies. Stop before production or any
// other phase. Only the root action changes the real game.
double preview(GameState s, int p, Pick pick, List<double> weights) {
  var after = apply(s, Action('pick', p, territory: pick.id));
  var replies = 0, total = 0.0;
  while (after.phase == 'select' && currentPlayer(after) != p) {
    final q = currentPlayer(after);
    final reply = rank(after, q, weights, 1).first;
    total += reply.score;
    replies++;
    after = apply(after, Action('pick', q, territory: reply.id));
  }
  final next = after.phase == 'select' ? rank(after, p, weights, 1).first.score : 0.0;
  final params = weights.length == allNames.length ? weights : previewStart;
  return pick.score + params[params.length - 2] * next + params.last * total / math.max(1, replies);
}

arena.Policy draft(List<double> weights, {bool lookAhead = false}) => (s, p) {
  if (s.phase != 'select') return classicAction(s, p);
  if (!actors(s).contains(p)) return null;
  final picks = rank(s, p, weights, lookAhead || weights.length == allNames.length ? 3 : 1);
  var best = picks.first;
  if (picks.length > 1) {
    var high = double.negativeInfinity;
    for (final pick in picks) {
      final score = preview(s, p, pick, weights);
      if (score > high) {
        high = score;
        best = pick;
      }
    }
  }
  return Action('pick', p, territory: best.id);
};

double result(arena.Scenario c, arena.Policy a, arena.Policy b, bool swap) {
  final row = arena.play(c, a, reference: b, swap: swap);
  return switch (row['outcome']) {
    'candidate' => 1,
    'reference' => 0,
    _ => 0.5,
  };
}

// Evaluate mirrored perturbations on the same map, switching every seat.
List<double> gradient(List<double> w, int round, int start, int cases, int jobs, double radius) {
  final update = List.filled(w.length, 0.0);
  // When tuning foresight, keep the position scorer fixed.
  final first = w.length == allNames.length ? features.length : 0;
  for (var i = start; i < cases; i += jobs) {
    final c = arena.Scenario.at('draft-train-$round', i);
    c.settings.selection = 'pick';
    if ((i ~/ 24 + round).isOdd) c.settings.citiesToWin = 0;
    final rng = Rng(hashSeed('direction-$round-$i'));
    final delta = List.generate(
      w.length,
      (i) => i < first
          ? 0.0
          : rng.chance(.5)
          ? 1.0
          : -1.0,
    );
    arena.Policy perturbed(double sign) => draft(List.generate(w.length, (k) => w[k] + sign * radius * (first == 0 ? scale[k] : 0.4) * delta[k]));
    final plus = perturbed(1), minus = perturbed(-1);
    final diff = result(c, plus, minus, false) + result(c, plus, minus, true) - 1;
    for (var k = 0; k < w.length; k++) {
      update[k] += diff * delta[k];
    }
  }
  return update;
}

Future<void> train(int rounds, int cases, int jobs, {List<double>? resume, int offset = 0, String? prefix}) async {
  if (offset < 0) throw ArgumentError('Generation offset must be nonnegative.');
  final w = [...(resume ?? initial)];
  for (var r = 0; r < rounds; r++) {
    final radius = resume == null ? 1.0 : 0.65 - 0.45 * r / rounds;
    final step = resume == null ? 1.5 - r / rounds : 0.75 - 0.55 * r / rounds;
    final parts = await Future.wait([for (var j = 0; j < jobs; j++) Isolate.run(() => gradient(w, offset + r, j, cases, jobs, radius))]);
    final g = List.generate(w.length, (k) => parts.fold<double>(0, (v, part) => v + part[k]));
    final length = math.sqrt(g.fold<double>(0, (a, x) => a + x * x));
    if (length > 0) {
      for (var k = 0; k < w.length; k++) {
        w[k] += (w.length == allNames.length ? 0.25 : scale[k]) * g[k] / length * step;
      }
    }
    final generation = offset + r + 1;
    if (prefix != null && ((r + 1) % 6 == 0 || r + 1 == rounds)) {
      File('$prefix-$generation.json').writeAsStringSync(jsonEncode(Map.fromIterables(allNames.take(w.length), w)));
    }
    stderr.writeln('Generation $generation: ${jsonEncode(w)}');
  }
  stdout.writeln(jsonEncode(Map.fromIterables(allNames.take(w.length), w)));
}

// The saver skips discretionary gold purchases when a city is still
// available. Everybody else uses the same policy after the draft.
Action? saver(GameState s, int p) {
  final move = classicAction(s, p);
  if (move != null && move.type == 'build' && move.pay == 'gold' && move.item != 'city' && territoriesOf(s, p).any((t) => canPlace(s, p, 'city', t))) {
    return Action('done', p);
  }
  return move;
}

List<double> loadWeights(String file) {
  final obj = jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>;
  if (obj.length != initial.length && obj.length != features.length && obj.length != allNames.length) throw FormatException('Unexpected weight count');
  return [for (final name in allNames.take(obj.length)) (obj[name] as num).toDouble()];
}

// Restore one feature group to its pre-training weights at a time.
const resetGroups = {
  'resources': {'gold', 'pasture', 'timber', 'ore', 'missingGood'},
  'ore': {'ore'},
  'pasture': {'pasture'},
  'missingGood': {'missingGood'},
  'nearby': {'neighborGoods', 'openGold'},
  'ports': {'seaReach', 'firstPort', 'domPort'},
  'borders': {'friendly', 'opposed', 'open', 'cluster', 'blocked', 'duelBorder', 'highBorder', 'domCluster'},
};

Map<String, arena.Policy> strategies(List<double> model) {
  arena.Policy variant(Map<String, double> changes) => draft([for (var i = 0; i < initial.length; i++) changes[features[i]] ?? initial[i]]);
  return {
    'current': classicAction,
    'saver': saver,
    'initial': draft(initial),
    'compact': variant({'friendly': 3.5, 'cluster': 2, 'opposed': -1.5, 'blocked': -1}),
    'harbor': variant({'seaReach': 3, 'firstPort': 3, 'timber': 5, 'domPort': 1}),
    'learned': draft(model),
    'preview': draft(model.length == allNames.length ? model.take(features.length).toList() : model, lookAhead: true),
  };
}

// One row per seed, per goal, per matchup. All comparisons use the
// same maps and seats. Hold out entire seed families during evaluation.
typedef Match = ({String row, int wins, int losses});
List<Match> matches(List<double> weights, String seed, int start, int cases, int jobs, String a, String b, List<double>? reference) {
  final policies = strategies(weights);
  if (reference != null) policies['reference'] = draft(reference);
  final reset = resetGroups[b];
  if (reset != null) {
    policies[b] = draft([for (var i = 0; i < weights.length; i++) reset.contains(allNames[i]) ? initial[i] : weights[i]]);
  }
  final rows = <Match>[];
  for (var i = start; i < cases; i += jobs) {
    for (final dom in [false, true]) {
      final c = arena.Scenario.at(seed, i);
      c.settings.selection = 'pick';
      if (dom) c.settings.citiesToWin = 0;
      final results = [
        for (final swap in [false, true]) arena.play(c, policies[a]!, reference: policies[b]!, swap: swap),
      ];
      final s = c.settings;
      final row = [
        a,
        b,
        i,
        dom ? 'domination' : 'cities',
        s.level,
        c.players,
        s.chance,
        s.abundance,
        s.map.kind == 'classic' ? 'classic' : s.map.size,
        for (final game in results) game['outcome'],
      ].join(',');
      rows.add((row: row, wins: results.where((g) => g['outcome'] == 'candidate').length, losses: results.where((g) => g['outcome'] == 'reference').length));
    }
  }
  return rows;
}

Future<void> league(List<double> weights, String seed, int cases, int jobs, List<String> entrants, {bool ablate = false, List<double>? reference}) async {
  final available = strategies(weights);
  if (reference != null) available['reference'] = draft(reference);
  if (ablate && !entrants.every(resetGroups.containsKey)) throw ArgumentError('Choose from ${resetGroups.keys}');
  final names = ablate
      ? [...(entrants.isEmpty ? resetGroups.keys : entrants), 'learned']
      : entrants.isEmpty
      ? available.keys.where((name) => name != 'preview').toList()
      : entrants;
  if (names.length < 2 || names.toSet().length != names.length || (!ablate && !names.every(available.containsKey))) {
    throw ArgumentError('Choose at least two distinct policies from ${available.keys}');
  }
  stdout.writeln('a,b,case,goal,level,players,chance,resources,world,first,swap');
  for (var i = ablate ? names.length - 1 : 1; i < names.length; i++) {
    for (var j = 0; j < i; j++) {
      final a = names[i], b = names[j];
      final chunks = await Future.wait([for (var k = 0; k < jobs; k++) Isolate.run(() => matches(weights, seed, k, cases, jobs, a, b, reference))]);
      var wins = 0, losses = 0;
      for (var r = 0; r < cases; r++) {
        final chunk = chunks[r % jobs];
        for (final row in chunk.skip(2 * (r ~/ jobs)).take(2)) {
          stdout.writeln(row.row);
          wins += row.wins;
          losses += row.losses;
        }
      }
      final caps = 4 * cases - wins - losses;
      final score = 100 * (wins + caps / 2) / (4 * cases);
      stderr.writeln('$a vs $b   $wins wins   $losses losses   $caps caps   ${score.toStringAsFixed(1)}%');
    }
  }
}

// Time both policies on identical positions from current-policy openings.
// Warm up on 24 maps and alternate the order to limit cache bias.
void benchmark(List<double> weights) {
  final policies = strategies(weights);
  final times = {'current': <int>[], 'learned': <int>[], 'preview': <int>[]};
  var changed = 0;
  final watch = Stopwatch();
  for (var i = 0; i < 312; i++) {
    final c = arena.Scenario.at('draft-speed', i);
    c.settings.selection = 'pick';
    var s = createGame(c.settings, [for (var p = 0; p < c.players; p++) PlayerSetup(colors[p].name, p, true)]);
    while (s.phase == 'select') {
      final p = actors(s).first;
      Action? action;
      final picks = <String, int>{};
      for (final name in s.version.isEven ? times.keys : times.keys.toList().reversed) {
        final policy = policies[name]!;
        watch
          ..reset()
          ..start();
        final pick = policy(s, p)!;
        watch.stop();
        picks[name] = pick.territory!;
        if (i >= 24) times[name]!.add(watch.elapsedTicks);
        if (name == 'current') action = pick;
      }
      if (i >= 24 && picks['preview'] != picks['learned']) changed++;
      s = apply(s, action!);
    }
  }
  stdout.writeln('Preview changed $changed picks');
  for (final entry in times.entries) {
    final samples = entry.value..sort();
    String percentile(int q) => (samples[samples.length * q ~/ 100] * 1e6 / watch.frequency).toStringAsFixed(2);
    stdout.writeln('${entry.key} n=${samples.length} median=${percentile(50)} p95=${percentile(95)} us');
  }
}

Future<void> main(List<String> args) async {
  if (args.length == 2 && args.first == 'bench') {
    benchmark(loadWeights(args[1]));
    return;
  }
  if (args.length < 4) {
    throw ArgumentError(
      'train rounds cases jobs | resume/expand/forecast rounds cases jobs weights.json offset prefix | '
      'compare weights.json cases jobs seed reference.json | league weights.json cases jobs seed [policies...] | ablate weights.json cases jobs seed [groups...] | bench weights.json',
    );
  }
  final cases = int.parse(args[2]), jobs = int.parse(args[3]);
  if (cases < 1 || jobs < 1 || jobs > 24) throw ArgumentError('Use positive cases and 1–24 jobs.');
  if (args.first == 'train' && args.length == 4 && int.parse(args[1]) > 0) {
    await train(int.parse(args[1]), cases, jobs);
  } else if ((args.first == 'resume' || args.first == 'expand' || args.first == 'forecast') && args.length == 7 && int.parse(args[1]) > 0) {
    final weights = loadWeights(args[4]);
    if (args.first == 'forecast') {
      if (weights.length != features.length) throw ArgumentError('Start with the 34-weight model');
      weights.addAll(previewStart);
    }
    if (args.first == 'expand' && weights.length != initial.length) throw ArgumentError('Start with the 18-weight model');
    if (args.first == 'expand') weights.addAll(List.filled(features.length - weights.length, 0.0));
    await train(int.parse(args[1]), cases, jobs, resume: weights, offset: int.parse(args[5]), prefix: args[6]);
  } else if (args.first == 'compare' && args.length == 6) {
    await league(loadWeights(args[1]), args[4], cases, jobs, ['reference', 'learned'], reference: loadWeights(args[5]));
  } else if (args.first == 'ablate' && args.length >= 5) {
    await league(loadWeights(args[1]), args[4], cases, jobs, args.skip(5).toList(), ablate: true);
  } else if (args.first == 'league' && args.length >= 5) {
    await league(loadWeights(args[1]), args[4], cases, jobs, args.skip(5).toList());
  } else {
    throw ArgumentError('Unknown experiment or invalid arguments.');
  }
}
