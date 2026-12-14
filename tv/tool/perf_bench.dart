// ignore_for_file: avoid_print
// Times the game's own work, as the app does it on every move: a computer
// lord choosing (nextAi), applying a move, and saving (the whole state as
// JSON). Whole games among computer lords, on large maps with many lords.
// Compile it ahead of time, as the app is:
//   dart build cli -t tool/perf_bench.dart -o build/perf && build/perf/bundle/bin/perf_bench

import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/map.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

class Times {
  final String name;
  final us = <int>[];
  final bool microseconds;
  Times(this.name, {this.microseconds = false});
  void add(Stopwatch w) => us.add(w.elapsedMicroseconds);
  String report() {
    if (us.isEmpty) return '$name: none';
    final s = [...us]..sort();
    String ms(int x) => microseconds ? x.toString() : (x / 1000).toStringAsFixed(2);
    final mean = s.reduce((a, b) => a + b) / s.length;
    return '${name.padRight(22)} n=${s.length.toString().padLeft(5)}  mean ${ms(mean.round())}  p50 ${ms(s[s.length ~/ 2])}  p95 ${ms(s[(s.length * 0.95).floor()])}  max ${ms(s.last)} ${microseconds ? 'us' : 'ms'}';
  }
}

void main(List<String> args) {
  final games = args.isNotEmpty ? int.parse(args.first) : 4;
  final choose = Times('nextAi (choose+apply)');
  final plan = Times('first attack', microseconds: true);
  final apply = Times('tryApply');
  final save = Times('toJson+jsonEncode');
  final load = Times('jsonDecode+fromJson');
  final mapInfo = Times('analyze (new map)');
  final create = Times('createGame');
  var bytes = 0, maxBytes = 0, moves = 0;
  for (var gi = 0; gi < games; gi++) {
    final settings = Settings(
      level: 4,
      selection: 'deal',
      seed: 'PERF$gi',
      map: MapChoice(size: 'large', water: gi.isEven ? 'medium' : 'high'),
    );
    final w = Stopwatch()..start();
    var s = createGame(settings, [for (var i = 0; i < 7; i++) PlayerSetup(colors[i].name, i, true, aiDepth: args.length > 1 ? int.parse(args[1]) : 2)]);
    create.add(w..stop());
    w
      ..reset()
      ..start();
    analyze(MapData(name: s.map.name, width: s.map.width, height: s.map.height, cells: [...s.map.cells]));
    mapInfo.add(w..stop());
    for (var i = 0; i < 20000 && s.phase != 'over'; i++) {
      w
        ..reset()
        ..start();
      final next = nextAi(s);
      choose.add(w..stop());
      if (next == null) break;
      if (next.action.type == 'plan' && s.conquest.attacksLeft == 2) plan.add(w);
      w
        ..reset()
        ..start();
      tryApply(s, next.action);
      apply.add(w..stop());
      s = next.after;
      moves++;
      if (i % 5 == 0) {
        w
          ..reset()
          ..start();
        final text = jsonEncode(s.toJson());
        save.add(w..stop());
        bytes = text.length;
        if (bytes > maxBytes) maxBytes = bytes;
        w
          ..reset()
          ..start();
        GameState.fromJson(jsonDecode(text) as Map<String, dynamic>);
        load.add(w..stop());
      }
    }
    print('game $gi: ${s.phase} in year ${s.year}, ${s.log.length} events, saved state ${(bytes / 1024).round()} KB');
  }
  print('$moves moves; largest saved state ${(maxBytes / 1024).round()} KB');
  for (final t in [choose, plan, apply, save, load, mapInfo, create]) {
    print(t.report());
  }
}
