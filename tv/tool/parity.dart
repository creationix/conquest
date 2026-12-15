// Plays all-computer games with the Dart engine and prints the final states
// as JSON, to compare with the TypeScript reference engine (see test/README).
//   dart run tool/parity.dart cases.json > dart.json

import 'dart:convert';
import 'dart:io';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

void main(List<String> args) {
  final cases = jsonDecode(File(args[0]).readAsStringSync()) as List;
  final out = [];
  for (final c in cases.cast<Map<String, dynamic>>()) {
    final settings = Settings.fromJson(c);
    final n = c['players'] as int;
    var s = createGame(settings, [
      for (var i = 0; i < n; i++)
        PlayerSetup(
          colors[i].name,
          i,
          true,
          personality: Personality.values.byName((c['styles'] as List?)?[i] as String? ?? 'balanced'),
          aiDepth: (c['aiDepths'] as List?)?[i] as int? ?? 2,
        ),
    ]);
    for (var steps = 0; s.phase != 'over' && steps < 4000; steps++) {
      final next = stepAi(s);
      if (next == null || identical(next, s)) break;
      s = next;
    }
    out.add(s.toJson());
  }
  stdout.writeln(jsonEncode(out));
}
