import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/core.dart' as core;
import 'package:conquest_tv/engine/types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/board_lab.dart' as lab;
import '../tool/campaigns.dart' as arena;
import 'campaigns_test.dart' show line;

void main() {
  final models = jsonDecode(File('tool/board_weights.json').readAsStringSync());
  final policy = lab.ValuePolicy(models['domination'], 32, 'dsctfra');

  test('playable skills match their tournament opponents on every decision', () {
    for (final dom in [true, false]) {
      final refined = ValuePolicy(models[dom ? 'domination' : 'cities'], 32, 'dsctfrah');
      for (final depth in [1, 2, 3]) {
        final c = arena.Scenario.at('skills-check', 22);
        c.settings.chance = 'medium';
        if (dom) c.settings.citiesToWin = 0;
        arena.play(
          c,
          (s, p) {
            final expected = depth == 3 ? refined.choose(s, p) : classicAction(s, p, depth: depth == 2 ? 3 : 1);
            final actual = chooseAction(s, p);
            expect(actual?.toJson(), expected?.toJson());
            return actual;
          },
          depth: depth,
          years: 12,
        );
      }
    }
  });

  test('Encantis uses the same feature order and weights for fitting and search', () {
    final s = line([0, 0, 1, 1]);
    s.territories.first.city = true;
    s.territories[1].site = 'gold';
    s.territories.last.catapult = true;
    s.players.first
      ..stockpile = 0
      ..stock = Stock(15);
    final x = lab.describe(s);
    expect(x.length, 32);
    expect([x[0], x[1], x[6], x[11], x[15], x[21]], [2, 1, 2, 2, 12, 1]);
    policy.prepare(s);
    core.assess();
    var score = 0;
    for (var i = 0; i < 16; i++) {
      score += policy.weights[i] * (x[i] - x[16 + i]);
    }
    expect(core.words[16], score);
    core.words[10] = 1;
    core.assess();
    expect(core.words[16], -score);
    s.territories.last.catapult = false;
    expect(lab.describe(s)[21], 0);
    expect(x[21], 1);
  });

  test('training learns from either seat and ignores eliminated players', () {
    final samples = <lab.Sample>[
      for (final seat in [0, 1])
        (
          x: Int32List(48)
            ..[0] = 1
            ..[16] = 1
            ..[16 * seat + 1] = 1,
          winner: seat,
          weight: 1.0,
        ),
    ];
    final before = lab.evaluate(samples, List.filled(16, 0.0));
    expect(before.loss, closeTo(0.693147, 0.00001));
    final after = lab.evaluate(samples, lab.fit(samples));
    expect(after.loss, lessThan(before.loss));
    expect(after.accuracy, 1);
  });

  test('high chance guard returns to ordinary decisions after year eight', () {
    final guarded = lab.ValuePolicy(models['domination'], 32, 'dsctfrah');
    final c = arena.Scenario.at('guard-check', 22);
    c.settings
      ..citiesToWin = 0
      ..chance = 'high';
    var checked = 0;
    arena.play(c, (s, p) {
      final move = guarded.choose(s, p);
      if (s.year > 8) {
        expect(move?.toJson(), classicAction(s, p)?.toJson());
        checked++;
      }
      return move;
    }, years: 12);
    expect(checked, greaterThan(0));
  });

  test('experimental planning leaves the game and ordinary planner untouched', () {
    final s = line([0, 0, 0, 1, 1]);
    s.territories[2].weapon = true;
    final state = jsonEncode(s.toJson());
    final ordinary = classicAction(s, 0)!.toJson();
    final move = policy.choose(s, 0)!.toJson();
    expect(jsonEncode(s.toJson()), state);
    expect(classicAction(s, 0)!.toJson(), ordinary);
    expect(policy.choose(s, 0)!.toJson(), move);
    final c = arena.Scenario.at('lab-regression', 18);
    c.settings.citiesToWin = 0;
    final baseline = arena.play(c, classicAction, years: 5);
    arena.play(c, policy.choose, reference: classicAction, years: 5);
    expect(arena.play(c, lab.ValuePolicy(models['domination'], 0, 'x').choose, years: 5), baseline);
  });
}
