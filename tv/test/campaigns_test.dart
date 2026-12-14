import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/campaigns.dart' as arena;

void main() {
  test('every block covers each rules level and seat count, with legal maps', () {
    for (var cell = 0; cell < 24; cell++) {
      final cases = List.generate(12, (i) => arena.Scenario.at('check', i * 24 + cell));
      expect(cases.map((c) => c.players).toSet(), {2 + cell % 6});
      final settings = cases.map((c) => c.settings);
      expect(settings.map((s) => s.level).toSet(), {1 + cell ~/ 6});
      expect(settings.map((s) => s.chance).toSet(), {'low', 'medium', 'high'});
      expect(settings.map((s) => s.abundance).toSet(), {'low', 'medium', 'high'});
      expect(settings.map((s) => s.selection).toSet(), {'pick', 'deal'});
      expect(settings.map((s) => s.citiesToWin).toSet(), {3, 4, 5, 6});
      expect(settings.map((s) => s.map.kind == 'classic' ? 'classic' : s.map.size).toSet(), {'small', 'medium', 'large', if (cell >= 12) 'classic'});
    }
  });

  test('seat swaps preserve identical policies, seed, and outcomes', () {
    final c = arena.Scenario.at('check', 9);
    final a = arena.play(c, chooseAction, reference: chooseAction);
    final b = arena.play(c, chooseAction, reference: chooseAction, swap: true);
    expect(a['winner'], isNotNull);
    expect(a['winner'], b['winner']);
    expect(a['actions'], b['actions']);
    expect({a['outcome'], b['outcome']}, {'candidate', 'reference'});
    expect(arena.play(c, chooseAction, years: 1)['outcome'], 'year-cap');
    expect(() => arena.play(c, (_, _) => null), throwsStateError);
    expect(() => arena.play(c, (_, p) => Action('attack', p)), throwsStateError);
  });

  test('decline if a trade partner spent the offered stock in another deal', () {
    final s = createGame(Settings(), [for (var i = 0; i < 3; i++) PlayerSetup('Lord $i', i, true)]);
    s.phase = 'trade';
    s.players[1].stock = Stock(0, 1);
    s.trade.offers.add(TradeOffer(1, 0, 1, Stock(2), Stock(0, 1)));
    final move = chooseAction(s, 1)!;
    expect(move.accept, false);
    expect(apply(s, move).trade.offers, isEmpty);
  });
}
