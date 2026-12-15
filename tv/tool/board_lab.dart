// Offline value experiment. See docs/board-value.md.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/core.dart' as core;
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

import 'campaigns.dart' as arena;

const fields = [
  'lands',
  'cities',
  'gear',
  'horses',
  'boats',
  'catapults',
  'gold',
  'iron',
  'coal',
  'timber',
  'pastures',
  'links',
  'exposed',
  'exposedCities',
  'secureBorders',
  'stock',
];
const sites = {'gold': 1, 'iron': 2, 'coal': 3, 'timber': 4, 'horses': 5};

void metadata(GameState s) {
  final w = core.words;
  for (var i = 0; i < s.territories.length; i++) {
    final t = s.territories[i];
    w[16000 + i] = (sites[t.site] ?? 0) + (t.catapult ? 8 : 0);
  }
}

Int32List describe(GameState s) {
  encodeBoard(s, 0, naval: false);
  metadata(s);
  core.describe();
  return core.words.sublist(16128, 16128 + s.players.length * fields.length);
}

typedef Sample = ({Int32List x, int winner, double weight});
typedef Dataset = ({List<Sample> samples, int caps});

Dataset sample(String suite, bool dom, int start, int cases, int stride) {
  final rows = <Sample>[];
  var caps = 0;
  for (var i = start; i < cases; i += stride) {
    final c = arena.Scenario.at(suite, i);
    if (dom) c.settings.citiesToWin = 0;
    final boards = <Int32List>[];
    var year = 0;
    Action? observe(GameState s, int p) {
      // Choose phases before seeing the result, never use the finished board.
      if (s.year != year && s.phase == const ['conquest', 'development', 'shipment', 'trade'][(s.year + i) % 4]) {
        year = s.year;
        if (year <= 8 || year % 5 == 0) boards.add(describe(s));
      }
      return chooseAction(s, p);
    }

    final row = arena.play(c, observe);
    final winner = row['winner'] as int?;
    if (winner == null) {
      caps++;
      continue;
    }
    for (final board in boards) {
      rows.add((x: board, winner: winner, weight: 1 / boards.length));
    }
  }
  return (samples: rows, caps: caps);
}

Future<Dataset> dataset(String suite, bool dom, int cases, int jobs) async {
  final chunks = await Future.wait([for (var j = 0; j < jobs; j++) Isolate.run(() => sample(suite, dom, j, cases, jobs))]);
  return (samples: [for (final chunk in chunks) ...chunk.samples], caps: chunks.fold<int>(0, (n, c) => n + c.caps));
}

// A shared linear score per surviving player, followed by softmax.
({double loss, double accuracy}) evaluate(List<Sample> rows, List<double> w, [List<double>? gradient]) {
  final scores = Float64List(7);
  var loss = 0.0, accuracy = 0.0, weight = 0.0;
  final n = fields.length;
  for (final row in rows) {
    final x = row.x;
    final count = x.length ~/ n;
    var high = double.negativeInfinity, best = -1;
    for (var p = 0; p < count; p++) {
      final b = p * n;
      if (x[b] == 0) {
        scores[p] = double.negativeInfinity;
        continue;
      }
      var v = 0.0;
      for (var j = 0; j < n; j++) {
        v += x[b + j] * w[j];
      }
      scores[p] = v;
      if (v > high) {
        high = v;
        best = p;
      }
    }
    var sum = 0.0;
    for (var p = 0; p < count; p++) {
      scores[p] = math.exp(scores[p] - high);
      sum += scores[p];
    }
    loss -= row.weight * math.log(scores[row.winner] / sum);
    if (best == row.winner) accuracy += row.weight;
    weight += row.weight;
    if (gradient == null) continue;
    for (var p = 0; p < count; p++) {
      if (scores[p] == 0) continue;
      final delta = row.weight * (scores[p] / sum - (p == row.winner ? 1 : 0));
      for (var j = 0; j < n; j++) {
        gradient[j] += x[p * n + j] * delta;
      }
    }
  }
  if (gradient != null) {
    for (var j = 0; j < n; j++) {
      gradient[j] /= weight;
    }
  }
  return (loss: loss / weight, accuracy: accuracy / weight);
}

List<double> fit(List<Sample> samples) {
  final w = List.filled(fields.length, 0.0);
  final m = List.filled(w.length, 0.0), v = List.filled(w.length, 0.0);
  for (var epoch = 1; epoch <= 150; epoch++) {
    final g = List.filled(w.length, 0.0);
    evaluate(samples, w, g);
    for (var j = 0; j < w.length; j++) {
      g[j] += 0.01 * w[j];
      m[j] = 0.9 * m[j] + 0.1 * g[j];
      v[j] = 0.999 * v[j] + 0.001 * g[j] * g[j];
      final rate = 0.035 * math.sqrt(1 - math.pow(0.999, epoch)) / (1 - math.pow(0.9, epoch));
      w[j] -= rate * m[j] / (math.sqrt(v[j]) + 1e-8);
    }
  }
  return w;
}

Future<void> train(int n, int jobs) async {
  final models = <String, Object>{};
  for (final dom in [true, false]) {
    final name = dom ? 'domination' : 'cities';
    final data = await dataset('value-fit', dom, n, jobs);
    stderr.writeln('$name train ${data.samples.length} positions ${data.caps} capped');
    final w = fit(data.samples);
    models[name] = Map.fromIterables(fields, w);
    stderr.writeln(models[name]);
    final hold = await dataset('value-test', dom, n ~/ 5, jobs);
    final simple = List.filled(w.length, 0.0)
      ..[0] = 0.1
      ..[1] = 1;
    stderr.writeln(
      '$name test ${hold.samples.length} positions ${hold.caps} capped. Simple ${evaluate(hold.samples, simple)} learned ${evaluate(hold.samples, w)}',
    );
  }
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(models));
}

class ValuePolicy {
  final List<int> weights;
  final int influence;
  final String phases;
  ValuePolicy(Map<String, dynamic> model, this.influence, this.phases) : weights = [for (final key in fields) ((model[key] as num) * 100000).round()];

  void prepare(GameState s) {
    metadata(s);
    core.words.setAll(16240, weights);
  }

  Action? choose(GameState s, int p) {
    // In volatile games, use learned rankings only for early conquests.
    final earlyOnly = phases.contains('h') && s.settings.chance == 'high';
    if (earlyOnly && s.year > 8) return chooseAction(s, p);
    void plan() {
      prepare(s);
      core.words[16256] = phases.contains('a') && s.settings.chance == 'high' ? 10 : influence;
      core.words[16257] = phases.contains('f') ? 1 : 0;
      core.words[16258] = phases.contains('r') ? 1 : 0;
      core.valuePlan();
    }

    final move = chooseAction(s, p, planner: influence == 0 ? null : plan);
    if (earlyOnly || move == null) return move;
    if (phases.contains('d') && move.type == 'build' && (move.item == 'city' || move.item == 'weapon')) {
      return place(s, p, move);
    }
    if (phases.contains('s') && move.type == 'done' && s.phase == 'shipment' && s.settings.level >= 4) return ship(s, p, move);
    if (phases.contains('c') && move.type == 'fireCatapult') return shot(s, p, move);
    if (phases.contains('t')) {
      if (move.type == 'offer' && decline(s, p, move.to!.single, move.give!, move.get!)) return Action('ready', p, ready: true);
      if (move.type == 'respond' && move.accept == true) {
        final o = s.trade.offers.firstWhere((x) => x.id == move.offer);
        if (decline(s, p, o.from, o.get, o.give)) return Action('respond', p, offer: o.id, accept: false);
      }
    }
    return move;
  }

  // A spare shipment can improve the next conquest without spending goods.
  Action ship(GameState s, int p, Action fallback) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    core.assess();
    final w = core.words;
    var high = w[16] + 7000;
    var best = fallback;
    for (final from in territoriesOf(s, p)) {
      final src = core.row(from);
      if (w[src + 4] + w[src + 5] == 0) continue;
      for (final to in neighbors(s, from)) {
        if (!owns(s, p, to)) continue;
        final dst = core.row(to);
        for (final field in [4, 5]) {
          if (w[src + field] == 0 || w[dst + field] != 0) continue;
          w[src + field] = 0;
          w[dst + field] = 1;
          core.assess();
          w[src + field] = 1;
          w[dst + field] = 0;
          if (w[16] > high) {
            high = w[16];
            best = Action(
              'ship',
              p,
              move: Move(field == 4 ? 'horse' : 'weapon', from: from, to: to),
            );
          }
        }
      }
    }
    return best;
  }

  // Re-evaluate only when a shot has already been selected. Favor the
  // tactical choice unless another piece gives a substantial advantage.
  Action shot(GameState s, int p, Action fallback) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    final w = core.words;
    var best = fallback, high = -1 << 30;
    for (final t in catapultTargets(s, p).keys) {
      for (final piece in shotOptions(s.territories[t])) {
        final i = switch (piece) {
          'horse' => core.row(t) + 4,
          'weapon' => core.row(t) + 5,
          'city' => core.row(t) + 6,
          'boat' => core.row(t) + 7,
          _ => 16000 + t,
        };
        final amount = piece == 'catapult' ? 8 : 1;
        w[i] -= amount;
        core.assess();
        w[i] += amount;
        final v = w[16] + (t == fallback.target && piece == fallback.item ? 14000 : 0);
        if (v > high) {
          high = v;
          best = Action('fireCatapult', p, target: t, item: piece);
        }
      }
    }
    return best;
  }

  // One-for-one swaps preserve stock totals. Project the new builds
  // unlocked by the deal before agreeing to help the strongest rival.
  int unlock(GameState s, int p, Stock give, Stock get) {
    final stock = s.players[p].stock;
    final after = stock.copy();
    for (final g in goods) {
      after[g] += get[g] - give[g];
    }
    var best = 0;
    for (final item in ['city', 'weapon', 'boat']) {
      final costs = recipes(s.settings.level, item);
      if (costs.any((r) => canPay(stock, r.cost)) || !costs.any((r) => canPay(after, r.cost))) continue;
      encodeBoard(s, p, naval: false);
      prepare(s);
      core.assess();
      final w = core.words, base = w[16];
      final field = item == 'city'
          ? 6
          : item == 'weapon'
          ? 5
          : 7;
      for (final t in territoriesOf(s, p)) {
        if (!canPlace(s, p, item, t)) continue;
        final i = core.row(t) + field;
        w[i]++;
        core.assess();
        w[i]--;
        best = math.max(best, w[16] - base);
      }
    }
    return best;
  }

  bool decline(GameState s, int p, int q, Stock give, Stock get) {
    if (!s.players[q].ai) return false;
    encodeBoard(s, p, naval: false);
    prepare(s);
    core.assess();
    final ours = core.words[16];
    core.words[10] = q;
    core.assess();
    if (core.words[16] < ours) return false;
    return unlock(s, q, get, give) > unlock(s, p, give, get) + 15000;
  }

  // Compare locations at identical cost. Keep tactical preferences on close calls.
  Action place(GameState s, int p, Action move) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    final w = core.words;
    final item = move.item!;
    final offset = item == 'city' ? 6 : 5;
    var best = move.territory!, high = -1 << 30;
    for (final t in territoriesOf(s, p)) {
      if (!canPlace(s, p, item, t)) continue;
      final i = core.row(t) + offset;
      w[i] = 1;
      core.assess();
      w[i] = 0;
      final score = w[16] + (move.territory == t ? 10000 : 0);
      if (score > high) {
        best = t;
        high = score;
      }
    }
    return Action('build', p, item: item, territory: best, pay: move.pay);
  }
}

Future<void> main(List<String> args) async {
  if (args.length < 3) throw ArgumentError('Expected train CASES JOBS or WEIGHTS INFLUENCE FLAGS [--self | --vs-short] [campaign options]');
  if (args.first == 'train') {
    final cases = int.parse(args[1]), jobs = int.parse(args[2]);
    if (cases < 5 || jobs < 1) throw ArgumentError('Need at least 5 cases and 1 worker');
    await train(cases, jobs);
    return;
  }
  final model = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final options = args.skip(3).toList();
  final self = options.remove('--self'), short = options.remove('--vs-short');
  if (self && short) throw ArgumentError('Choose one comparison');
  final dom = options.contains('--domination=true');
  final w = model[dom ? 'domination' : 'cities'] as Map<String, dynamic>;
  final influence = int.parse(args[1]);
  final policy = ValuePolicy(w, influence, args[2]);
  final other = ValuePolicy(w, influence, args[2].replaceAll(RegExp('[fr]'), ''));
  await arena.runCampaigns(
    options,
    candidate: policy.choose,
    reference: self
        ? null
        : short
        ? other.choose
        : chooseAction,
  );
}
