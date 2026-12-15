// The Dart engine must play exactly like the TypeScript reference: the same seed
// gives the same map, the same deal and, with computer lords, the same game.
// Expected results come from tool/parity.ts (the TypeScript engine).

import 'dart:convert';
import 'dart:io';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = (jsonDecode(File('test/parity_cases.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final expected = (jsonDecode(File('test/parity_expected.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  for (var i = 0; i < cases.length; i++) {
    final c = cases[i];
    test('game ${c['seed']} (level ${c['level']}, ${c['selection']}, ${c['map']['kind']} ${c['map']['size']})', () {
      var s = createGame(Settings.fromJson(c), [
        for (var p = 0; p < (c['players'] as int); p++)
          PlayerSetup(
            colors[p].name,
            p,
            true,
            personality: Personality.values.byName((c['styles'] as List?)?[p] as String? ?? 'balanced'),
            aiDepth: (c['aiDepths'] as List?)?[p] as int? ?? 2,
          ),
      ]);
      for (var steps = 0; s.phase != 'over' && steps < 4000; steps++) {
        final next = stepAi(s);
        if (next == null || identical(next, s)) break;
        s = next;
      }
      final want = expected[i];
      expect(s.map.cells, want['cells']);
      expect(s.phase, 'over');
      expect(s.winner, want['winner']);
      expect(s.year, want['year']);
      expect(s.version, want['version']);
      expect(s.eventCount, want['eventCount']);
      expect(s.seed, want['seed']);
      expect([for (final t in s.territories) t.owner], want['owners']);
      expect([for (final p in s.players) p.stock.toJson()], want['stocks']);
      // Round-trip through JSON to compare events the way the web version writes them.
      final events = jsonDecode(jsonEncode([for (final e in s.log.sublist(s.log.length - 20)) e.toJson()]));
      expect(events, _withoutNulls(want['lastEvents']));
    });
  }

  test('a saved game loads back the same', () {
    final c = cases[2];
    var s = createGame(Settings.fromJson(c), [
      for (var p = 0; p < 3; p++)
        PlayerSetup(
          colors[p].name,
          p,
          true,
          personality: Personality.values.byName((c['styles'] as List?)?[p] as String? ?? 'balanced'),
          aiDepth: (c['aiDepths'] as List?)?[p] as int? ?? 2,
        ),
    ]);
    for (var i = 0; i < 60; i++) {
      s = stepAi(s) ?? s;
    }
    final json = jsonEncode(s.toJson());
    expect(jsonEncode(GameState.fromJson(jsonDecode(json) as Map<String, dynamic>).toJson()), json);
  });
}

/// The web version writes `"force": null`; the Dart port leaves such keys out.
Object? _withoutNulls(Object? x) => switch (x) {
  Map m => {
    for (final e in m.entries)
      if (e.value != null) e.key: _withoutNulls(e.value),
  },
  List l => [for (final v in l) _withoutNulls(v)],
  _ => x,
};
