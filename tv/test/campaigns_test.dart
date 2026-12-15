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

GameState coast(List<int> cells, String phase, {int height = 1}) {
  final base = line([0, 0, 1]);
  base.players.first.stockpile = 0;
  base.territories.last.city = true;
  return GameState(
    settings: Settings(level: 4, citiesToWin: 0, chance: 'low'),
    seed: 1,
    players: base.players,
    territories: base.territories,
    order: base.order,
    phase: phase,
    year: 2,
    map: MapData(name: 'Coast', width: cells.length ~/ height, height: height, cells: cells),
  );
}

void main() {
  test('buy on the useful sea even when the same land has an earlier berth', () {
    final s = coast([0, -1, 1, -1, 2], 'development');
    s.territories[1].weapon = true;
    s.players.first.stock = Stock(3);
    final action = chooseAction(s, 0)!;
    expect([action.item, action.territory, action.sea, action.pay], ['boat', 1, 1, 'gold']);
    expect(apply(s, action).territories[1].boats, [1]);
    s.players.first.stock = Stock(3, 0, 0, 3);
    expect(chooseAction(s, 0)!.pay, 'goods');
    s.players.first.stock = Stock(3);
    s.territories.last.boats.add(1);
    expect(chooseAction(s, 0)!.item, isNot('boat'));
  });

  test('save for the winning city even when a new sea route is available', () {
    final s = coast([0, -1, 1, -1, 2], 'development');
    s.territories[1].weapon = true;
    s.territories.first.city = true;
    s.players.first.stock = Stock(4);
    s.settings.citiesToWin = 2;
    expect(chooseAction(s, 0)!.item, 'city');
  });

  test('ferry cargo to support a friendly port beside an inland city', () {
    final s = coast([0, -1, 1, 2], 'shipment');
    s.territories.first
      ..weapon = true
      ..boats.add(0);
    final action = chooseAction(s, 0)!;
    expect(action.move?.kind, 'boat');
    expect(action.move?.weapon, isTrue);
    expect(action.move?.to, 1);
    final next = apply(s, action);
    expect(next.territories[1].weapon, isTrue);
    expect(bearing(next, 0, 2), greaterThanOrEqualTo(defense(next, 2)));
    s.settings.level = 3;
    expect(chooseAction(s, 0)!.type, 'done');
  });

  test('move an idle boat to a port with cargo on the same sea', () {
    final islands = coast([0, -1, 1, -1, 2, -1, -1, -1, -1, -1], 'shipment', height: 2);
    islands.territories.first.boats.add(0);
    islands.territories[1].weapon = true;
    final action = chooseAction(islands, 0)!;
    expect(action.move?.to, 1);
    expect(apply(islands, action).territories[1].boats, [0]);
  });

  test('catapults need a free friendly land in Domination', () {
    final s = line([0, 1])..phase = 'development';
    s.players.first
      ..stockpile = 0
      ..stock = Stock(4, 3, 2, 3);
    const build = Action('buildCatapult', 0, territory: 0);
    expect(tryApply(s, build).error, isNotNull);
    s.settings.citiesToWin = 0;
    expect(tryApply(s, const Action('buildCatapult', 0, territory: 1)).error, isNotNull);
    expect(tryApply(s, const Action('buildCatapult', 0)).error, isNotNull);
    final built = apply(s, build);
    expect(s.players.first.stock.total, 12);
    expect(built.players.first.stock.total, 12 - catapultCost);
    final saved = GameState.fromJson(jsonDecode(jsonEncode(built)) as Map<String, dynamic>);
    expect(saved.territories.first.catapult, isTrue);
    saved.players.first.stock = Stock(20);
    expect(tryApply(saved, build).error, isNotNull);
    s.players.first.stock = Stock(catapultCost - 1);
    expect(tryApply(s, build).error, isNotNull);
  });

  test('build 7 saves give the old purchase a home without duplicating it', () {
    final s = line([0, 0, 1]);
    s.settings.citiesToWin = 0;
    s.players[0].stockpile = 1;
    final json = jsonDecode(jsonEncode(s)) as Map<String, dynamic>;
    json['players'][0]['catapult'] = true;
    json['players'][1]['catapult'] = true;
    final restored = GameState.fromJson(json);
    expect(restored.territories.map((t) => t.catapult), [false, true, true]);
    expect(restored.players[0].toJson().containsKey('catapult'), isFalse);
  });

  test('range moves with the piece, not the frontier', () {
    final s = line([0, 0, ...List.filled(14, 1)]);
    s.settings.citiesToWin = 0;
    s.players.first
      ..stockpile = 0
      ..stock = Stock(shotCost);
    s.territories.first.catapult = true;
    s.territories.last.weapon = true;
    expect(catapultTargets(s, 0), isEmpty);
    s.phase = 'shipment';
    const move = Move('catapult', from: 0, to: 1);
    final next = apply(s, Action('ship', 0, move: Move.fromJson(move.toJson())));
    expect(next.territories.first.catapult, isFalse);
    next
      ..phase = 'conquest'
      ..turn = 0;
    expect(catapultTargets(next, 0), {15: 1});
    expect(s.territories.first.catapult, isTrue);
    s.territories[1].catapult = true;
    expect(() => validateMove(s, 0, move), throwsA(isA<RuleError>()));
    expect(() => validateMove(s, 0, const Move('catapult', from: 0, to: 2)), throwsA(isA<RuleError>()));
  });

  test('one boat transports a catapult alone, horses cannot', () {
    final base = line([0, 0, 1]);
    final s = GameState(
      settings: Settings(level: 3, citiesToWin: 0),
      seed: 1,
      players: base.players,
      territories: base.territories,
      order: base.order,
      phase: 'shipment',
      map: MapData(name: 'Bay', width: 5, height: 1, cells: [0, -1, -1, 1, 2]),
    );
    s.territories.first
      ..catapult = true
      ..horse = true
      ..boats.add(0);
    const move = Move('boat', from: 0, to: 1, sea: 0, catapult: true);
    final next = apply(s, Action('ship', 0, move: Move.fromJson(move.toJson())));
    expect(next.territories[1].boats, [0]);
    expect(next.territories[1].catapult, isTrue);
    expect(next.territories.first.horse, isTrue);
    expect(next.territories.first.catapult, isFalse);
    expect(() => validateMove(s, 0, const Move('boat', from: 0, to: 1, sea: 0, horse: true, catapult: true)), throwsA(isA<RuleError>()));
    s.settings.level = 4;
    expect(() => validateMove(s, 0, const Move('horse', from: 0, to: 1, catapult: true)), throwsA(isA<RuleError>()));
    s.territories[1].owner = 1;
    s
      ..phase = 'conquest'
      ..conquest = ConquestState(2);
    const boat = Force('boat', 0, sea: 0, catapult: true);
    s.settings.chance = 'low'; // A tied attack wins deterministically.
    final planned = apply(s, Action('plan', 0, target: 1, force: Force.fromJson(boat.toJson())));
    final won = apply(planned, const Action('attack', 0));
    expect(won.territories[1].catapult, isTrue);
    expect(won.territories.first.catapult, isFalse);
  });

  test('catapults move in on a win and can be captured', () {
    final s = line([0, 1]);
    s.settings.citiesToWin = 0;
    s.territories[0]
      ..catapult = true
      ..weapon = true;
    final planned = apply(s, const Action('plan', 0, target: 1, force: Force('catapult', 0)));
    final won = apply(planned, const Action('attack', 0));
    expect(won.territories.last.catapult, isTrue);
    expect(won.territories.first.catapult, isFalse);
    s.territories[0].catapult = false;
    s.territories[1].catapult = true;
    final captured = apply(apply(s, const Action('plan', 0, target: 1)), const Action('attack', 0));
    expect(captured.territories.last.owner, 0);
    expect(captured.territories.last.catapult, isTrue);
  });

  test('a rear catapult can target a rear piece, with the enemy catapult first', () {
    final s = line([0, 0, 1, 1]);
    s.settings.citiesToWin = 0;
    s.players.first
      ..stockpile = 0
      ..stock = Stock(shotCost);
    s.territories.first.catapult = true;
    s.territories.last
      ..catapult = true
      ..weapon = true
      ..city = true;
    expect(catapultTargets(s, 0), {3: 0});
    GameState fire(String? item) => apply(s, Action.fromJson(Action('fireCatapult', 0, target: 3, item: item).toJson()));
    final auto = fire(null);
    expect(auto.territories.last.catapult, isFalse);
    expect(auto.territories.last.weapon, isTrue);
    final chosen = fire('city');
    expect(chosen.territories.last.catapult, isTrue);
    expect(chosen.territories.last.city, isFalse);
    expect(chosen.log.last.event['item'], 'city');
    expect(() => fire('horse'), throwsA(isA<RuleError>()));
    expect(() => fire('stockpile'), throwsA(isA<RuleError>()));
    s.territories.last
      ..weapon = false
      ..city = false;
    expect(fire('catapult').territories.last.catapult, isFalse);
  });

  test('a shot removes exactly one asset without taking land or loot', () {
    var s = line([0, 1]);
    s.settings.citiesToWin = 0;
    s.territories.first.catapult = true;
    s.players.first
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
      s.territories[p.id].catapult = true;
      p
        ..stock = Stock(2 * shotCost)
        ..stockpile = p.id;
      s.territories[p.id].city = true;
    }
    s.conquest.attacksLeft = 0;
    final hit = apply(s, const Action('fireCatapult', 0, target: 1, item: 'city'));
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
    s.territories.first.catapult = true;
    s.players.first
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

  test('computer uses the independent action after regular moves are exhausted', () {
    final s = line([0, 1]);
    s.settings.citiesToWin = 0;
    s.conquest.attacksLeft = 0;
    s.players.first
      ..stockpile = 0
      ..stock = Stock(shotCost);
    s.territories.first.catapult = true;
    s.territories.last.city = true;
    final shot = chooseAction(s, 0)!;
    expect(shot.type, 'fireCatapult');
    expect(chooseAction(apply(s, shot), 0)!.type, 'done');
  });

  test('Builder invests while Rival saves for a catapult at the same skill', () {
    final s = line([0, 0, 1])
      ..phase = 'development'
      ..year = 8;
    s.settings.citiesToWin = 0;
    s.players.first
      ..stockpile = 0
      ..stock = Stock(catapultCost)
      ..personality = Personality.builder;
    expect(chooseAction(s, 0)!.item, 'city');
    s.players.first.personality = Personality.rival;
    expect(chooseAction(s, 0)!.type, 'buildCatapult');
  });

  test('mixed skills survive the lobby, a game copy and a saved game', () {
    final setup = Setup(Settings(), [
      PlayerSetup('Red', 0, true, aiDepth: 1, personality: Personality.builder),
      PlayerSetup('Blue', 1, true),
      PlayerSetup('Green', 2, true, aiDepth: 3),
    ]);
    expect(setup.players[1].toJson().containsKey('aiDepth'), isFalse);
    final lobby = Setup.fromJson(jsonDecode(jsonEncode(setup)) as Map<String, dynamic>);
    final game = createGame(lobby.settings, lobby.players).copy();
    final saved = GameState.fromJson(jsonDecode(jsonEncode(game)) as Map<String, dynamic>);
    expect(saved.players.map((p) => p.personality), [Personality.builder, Personality.balanced, Personality.balanced]);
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

  test('Casual opens a contested frontier while deeper planners protect both new cities', () {
    final s = line([0, 0, 1, 0, 0])..phase = 'development';
    s.players[0]
      ..stock = Stock(8)
      ..stockpile = 0;
    s.territories[0].site = 'gold';
    s.territories[2]
      ..city = true
      ..weapon = true;
    for (final depth in [2, 3]) {
      s.players[0].aiDepth = depth;
      final home = apply(s, chooseAction(s, 0)!);
      final safe = apply(home, chooseAction(home, 0)!);
      expect(safe.territories[0].city && safe.territories[4].city, isTrue);
    }
    s.players[0].aiDepth = 1;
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
    // Strategic prefers the sheltered site. Expert sees the extra income.
    expect(chooseAction(s, 0)!.territory, 1);
    s.players[0].aiDepth = 3;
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
