import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/campaigns.dart' as arena;
import '../tool/strategy_lab.dart' as lab;

void main() {
  final weights = lab.loadWeights('tool/draft_weights.json');
  test('each model uses only legal picks and leaves later decisions to the game AI', () {
    expect(lab.scale.length, lab.features.length);
    expect(lab.initial.length, weights.length);
    final expanded = [...weights, ...List.filled(lab.features.length - weights.length, 0.0)];
    final policies = lab.strategies(weights)
      ..['expanded'] = lab.draft(expanded)
      ..['narrow'] = lab.draft(lab.loadWeights('tool/draft_18_60.json'))
      ..['wide'] = lab.draft(lab.loadWeights('tool/draft_34_60.json'))
      ..['forecast'] = lab.draft(lab.loadWeights('tool/draft_36_72.json'));
    for (final i in [0, 8, 15, 23]) {
      final c = arena.Scenario.at('check-draft', i);
      c.settings.selection = 'pick';
      var s = createGame(c.settings, [for (var p = 0; p < c.players; p++) PlayerSetup(colors[p].name, p, true)]);
      while (s.phase == 'select') {
        final p = actors(s).first;
        final before = jsonEncode(s);
        for (final policy in policies.values) {
          final a = policy(s, p)!;
          expect(a.type, 'pick');
          expect(s.territories[a.territory!].owner, -1);
          expect(a.player, p);
        }
        expect(policies['expanded']!(s, p)!.territory, policies['learned']!(s, p)!.territory);
        expect(jsonEncode(s), before);
        s = apply(s, policies['learned']!(s, p)!);
      }
      final p = actors(s).first;
      expect(policies['learned']!(s, p)?.toJson(), chooseAction(s, p)?.toJson());
    }
  });

  test('each training pair contributes the same vote regardless of worker count', () {
    final all = lab.gradient(weights, 24, 0, 4, 1, 0.65);
    final left = lab.gradient(weights, 24, 0, 4, 2, 0.65);
    final right = lab.gradient(weights, 24, 1, 4, 2, 0.65);
    expect([for (var i = 0; i < weights.length; i++) left[i] + right[i]], all);
  });

  test('foresight starts at the fixed preview and only updates two future weights', () {
    final wide = lab.loadWeights('tool/draft_34_60.json');
    final trained = lab.loadWeights('tool/draft_36_72.json');
    expect(trained.take(wide.length), wide);
    final before = [...wide, ...lab.previewStart];
    final c = arena.Scenario.at('lookahead', 19);
    c.settings.selection = 'pick';
    final s = createGame(c.settings, [for (var p = 0; p < c.players; p++) PlayerSetup(colors[p].name, p, true)]);
    final p = actors(s).first;
    expect(lab.draft(before)(s, p)!.territory, lab.draft(wide, lookAhead: true)(s, p)!.territory);
    final g = lab.gradient(before, 60, 0, 4, 1, .65);
    expect(g.take(wide.length), everyElement(0.0));
  });

  test('matching policies split the score when seats are reversed', () {
    final policy = lab.draft(weights);
    final c = arena.Scenario.at('check-draft', 1);
    c.settings.selection = 'pick';
    expect(lab.result(c, policy, policy, false) + lab.result(c, policy, policy, true), 1);
  });
}
