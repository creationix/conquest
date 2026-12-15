import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/map.dart' show MapData;
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/net/room.dart' show Setup;
import 'package:flutter_test/flutter_test.dart';

import '../tool/campaigns.dart' as arena;

GameState line(List<int> owners) => GameState(
  settings: Settings(chance: 'low'),
  map: MapData(name: 'Line', width: owners.length, height: 1, cells: List.generate(owners.length, (i) => i)),
  seed: 1,
  players: [for (var i = 0; i < 2; i++) Player(id: i, name: 'Lord $i', color: i, ai: true)],
  territories: [for (final owner in owners) TerritoryState(owner: owner)],
  order: [0, 1],
  phase: 'conquest',
  year: 2,
  conquest: ConquestState(2),
);

GameState market() {
  final s = line([0, 0, 1, 1, 2, 2])..phase = 'trade';
  s.players.add(Player(id: 2, name: 'Human', color: 2, ai: false));
  s.order.add(2);
  s.players[0].stock = Stock(1, 2, 0, 1);
  s.players[1].stock = Stock(1, 0, 2, 1);
  s.players[2].stock = Stock(1, 0, 2, 1);
  return s;
}

void main() {
  test('catapults are permanent, Domination-only and paid for once', () {
    final s = line([0, 1])..phase = 'development';
    s.players.first
      ..stockpile = 0
      ..stock = Stock(4, 3, 2, 3);
    const build = Action('buildCatapult', 0);
    expect(tryApply(s, build).error, isNotNull);
    s.settings.citiesToWin = 0;
    final built = apply(s, build);
    expect(s.players.first.stock.total, 12);
    expect(built.players.first.stock.total, 12 - catapultCost);
    final saved = GameState.fromJson(jsonDecode(jsonEncode(built)) as Map<String, dynamic>);
    expect(saved.players.first.catapult, isTrue);
    saved.players.first.stock = Stock(20);
    expect(tryApply(saved, build).error, isNotNull);
    s.players.first.stock = Stock(catapultCost - 1);
    expect(tryApply(s, build).error, isNotNull);
  });

  test('a shot removes exactly one asset without taking land or loot', () {
    var s = line([0, 1]);
    s.settings.citiesToWin = 0;
    s.players.first
      ..catapult = true
      ..stockpile = 0
      ..stock = Stock(5 * shotCost);
    s.players.last
      ..stockpile = 1
      ..stock = Stock(14);
    s.territories.last = TerritoryState(owner: 1, site: 'iron', weapon: true, city: true, boats: [0, 1], horse: true);
    const shot = Action('fireCatapult', 0, target: 1);
    final action = Action.fromJson(shot.toJson());
    for (final item in ['weapon', 'city', 'boat', 'boat', 'horse']) {
      final before = s;
      s = apply(s, action);
      expect(catapultHit(before.territories.last), item);
      expect(s.log.last.event['item'], item);
      expect(s.players.first.stock.total, before.players.first.stock.total - shotCost);
      expect(s.territories.last.owner, 1);
      expect(s.territories.last.site, 'iron');
      expect(s.players.last.stockpile, 1);
      expect(s.players.last.stock.gold, 14);
      expect(s.conquest.attacksLeft, before.conquest.attacksLeft);
      expect(tryApply(s, shot).error, isNotNull);
      s = GameState.fromJson(jsonDecode(jsonEncode(s)) as Map<String, dynamic>);
      expect(s.conquest.firedCatapult, isTrue);
      s.conquest = ConquestState(2);
    }
    s.players.first.stock = Stock(9);
    expect(tryApply(s, shot).error, isNotNull);
  });

  test('a catapult can still fire after both attacks and resets for the next lord', () {
    final s = line([0, 1]);
    s.settings.citiesToWin = 0;
    for (final p in s.players) {
      p
        ..catapult = true
        ..stock = Stock(2 * shotCost)
        ..stockpile = p.id;
      s.territories[p.id].city = true;
    }
    s.conquest.attacksLeft = 0;
    final hit = apply(s, const Action('fireCatapult', 0, target: 1));
    expect(hit.conquest.attacksLeft, 0);
    expect(hit.conquest.firedCatapult, isTrue);
    final next = apply(hit, const Action('done', 0));
    expect(next.conquest.firedCatapult, isFalse);
    expect(catapultTargets(next, 1), {0: 1});
  });

  test('range includes water and rejects empty, friendly and distant targets', () {
    final base = line([0, 1, 1, 1]);
    final s = GameState(
      settings: base.settings,
      seed: 1,
      players: base.players,
      territories: base.territories,
      order: base.order,
      phase: 'conquest',
      conquest: ConquestState(2),
      map: MapData(name: 'Channel', width: 16, height: 1, cells: [0, 1, ...List.filled(12, -1), 2, 3]),
    );
    s.settings.citiesToWin = 0;
    s.players.first
      ..catapult = true
      ..stockpile = 0
      ..stock = Stock(shotCost);
    for (final t in s.territories) {
      t.city = true;
    }
    s.territories[1].city = false;
    expect(catapultTargets(s, 0), {2: 0});
    for (final t in [-1, 0, 1, 3, 4]) {
      expect(tryApply(s, Action('fireCatapult', 0, target: t)).error, isNotNull);
    }
    s.conquest.plan = AttackPlan(1, 1, null, []);
    expect(catapultTargets(s, 0), isEmpty);
    s.conquest.plan = null;
    s.players.first.stock = Stock(shotCost - 1);
    expect(catapultTargets(s, 0), isEmpty);
  });

  test('mixed skills survive the lobby, a game copy and a saved game', () {
    final setup = Setup(Settings(), [PlayerSetup('Red', 0, true, aiDepth: 1), PlayerSetup('Blue', 1, true), PlayerSetup('Green', 2, true, aiDepth: 3)]);
    expect(setup.players[1].toJson().containsKey('aiDepth'), isFalse);
    final lobby = Setup.fromJson(jsonDecode(jsonEncode(setup)) as Map<String, dynamic>);
    final game = createGame(lobby.settings, lobby.players).copy();
    final saved = GameState.fromJson(jsonDecode(jsonEncode(game)) as Map<String, dynamic>);
    expect(saved.players.map((p) => p.aiDepth), [1, 2, 3]);
  });

  test('bring a unit on the first capture to make the second one possible', () {
    final s = line([0, 1, 1]);
    s.territories[0].weapon = true;
    s.territories[2].city = true;
    final plan = chooseAction(s, 0)!;
    expect(plan.force?.kind, 'weapon');
    expect(s.territories[0].weapon, isTrue);
    expect(s.territories[1].owner, 1);
    final next = apply(apply(s, plan), Action('attack', 0));
    expect(chooseAction(next, 0)!.target, 2);
  });

  test('two affordable cities can open a contested frontier', () {
    final s = line([0, 0, 1, 0, 0])..phase = 'development';
    s.players[0]
      ..stock = Stock(8)
      ..stockpile = 0;
    s.territories[0].site = 'gold';
    s.territories[2]
      ..city = true
      ..weapon = true;
    final first = apply(s, chooseAction(s, 0)!);
    final second = apply(first, chooseAction(first, 0)!);
    expect(second.territories[1].city && second.territories[3].city, isTrue);
    expect(previewAttack(first, 0, 2, null).possible, isFalse);
    expect(previewAttack(second, 0, 2, null).possible, isTrue);
  });

  test('a fair swap completes both cities and gives the person priority', () {
    final s = market();
    final offer = chooseAction(s, 0)!;
    expect(offer.to, [2]);
    expect(offer.give!.iron, 1);
    expect(offer.get!.coal, 1);
    final pending = apply(s, offer);
    final next = apply(pending, Action('respond', 2, offer: pending.trade.offers.single.id, accept: true));
    for (final seat in [0, 2]) {
      expect(affordable(s, seat), isNot(contains('city')));
      expect(affordable(next, seat), contains('city'));
    }
    expect(chooseAction(next, 0)!.type, 'ready');
  });

  test('do not reopen a finished human turn or repeat a declined offer', () {
    final s = market();
    s.trade.ready.add(2);
    expect(chooseAction(s, 0)!.to, [1]);
    s.trade.ready.clear();
    final pending = apply(s, chooseAction(s, 0)!);
    final next = apply(pending, Action('respond', 2, offer: pending.trade.offers.single.id, accept: false));
    next.players[1].stock = Stock(1, 2, 0, 1);
    expect(chooseAction(next, 1)!.type, 'ready');
  });

  test('do not trade away a complete city for duplicate goods', () {
    final s = market();
    s.players[0].stock = Stock(1, 1, 1, 1);
    s.players[2].stock = Stock(0, 0, 6);
    final pending = apply(s, Action('offer', 2, to: [0], give: Stock(0, 0, 6), get: Stock(1)));
    expect(chooseAction(pending, 0)!.accept, false);
  });

  test('take the approach to a city only when a second attack remains', () {
    final s = line([1, 0, 1, 1, 0]);
    s.territories[0].site = 'gold';
    s.territories[1]
      ..weapon = true
      ..horse = true;
    s.territories[3].city = true;
    s.territories[4].horse = true;
    s.players[0].aiDepth = 1;
    expect(chooseAction(s, 0)!.target, 0);
    s.players[0].aiDepth = 3;
    expect(chooseAction(s, 0)!.target, 2);
    s.players[0].aiDepth = 2;
    final plan = chooseAction(s, 0)!;
    expect(plan.target, 2);
    final pending = apply(s, plan);
    final captured = apply(pending, chooseAction(pending, 0)!);
    expect(captured.territories[2].owner, 0);
    expect(chooseAction(captured, 0)!.target, 3);
    s.conquest.attacksLeft = 1;
    expect(chooseAction(s, 0)!.target, 0);
  });

  test('build where a city adds production instead of covering the same mine twice', () {
    final s = line([0, 0, 0, 0, 0, 1])..phase = 'development';
    s.players[0]
      ..stock = Stock(4)
      ..stockpile = 0;
    s.territories[0].city = true;
    s.territories[1].site = 'gold';
    s.territories[2].site = 'horses';
    s.territories[4].site = 'timber';
    final move = chooseAction(s, 0)!;
    expect(move.item, 'city');
    expect(isDoubled(s, 4), false);
    expect(isDoubled(apply(s, move), 4), true);
  });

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
