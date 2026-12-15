// Offline value experiment. See docs/board-value.md.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/core.dart' as core;
import 'package:conquest_tv/engine/types.dart';

import 'campaigns.dart' as arena;

export 'package:conquest_tv/engine/ai.dart' show ValuePolicy, fields;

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
      return classicAction(s, p);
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
        : classicAction,
  );
}
