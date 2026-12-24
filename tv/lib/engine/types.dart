// Game state types. They mirror src/engine/types.ts, and their JSON matches
// the web version's, so a state can be compared (and saved) as plain JSON.

import 'map.dart';

// Phases, chance, goods and the like are plain strings, as in the web version.
const goods = ['gold', 'iron', 'coal', 'timber'];

class Stock {
  int gold, iron, coal, timber;
  Stock([this.gold = 0, this.iron = 0, this.coal = 0, this.timber = 0]);
  Stock copy() => Stock(gold, iron, coal, timber);
  int operator [](String g) => switch (g) {
    'gold' => gold,
    'iron' => iron,
    'coal' => coal,
    _ => timber,
  };
  void operator []=(String g, int v) {
    switch (g) {
      case 'gold':
        gold = v;
      case 'iron':
        iron = v;
      case 'coal':
        coal = v;
      default:
        timber = v;
    }
  }

  int get total => gold + iron + coal + timber;
  bool get isEmpty => total == 0;
  Map<String, Object?> toJson() => {'gold': gold, 'iron': iron, 'coal': coal, 'timber': timber};
  factory Stock.fromJson(Map<String, dynamic> j) => Stock(j['gold'] as int, j['iron'] as int, j['coal'] as int, j['timber'] as int);
}

/// Every map is generated. Saves and online games still say so, as `kind`:
/// until 1.4.0 there was another, and settings that chose it now get this one.
class MapChoice {
  String size; // small | medium | large
  String water; // low | medium | high
  MapChoice({this.size = 'medium', this.water = 'medium'});
  MapChoice copy() => MapChoice(size: size, water: water);
  Map<String, Object?> toJson() => {'kind': 'random', 'size': size, 'water': water};
  factory MapChoice.fromJson(Map<String, dynamic> j) => MapChoice(size: j['size'] as String, water: j['water'] as String);
}

class Settings {
  int level; // 1..4
  String chance; // low | medium | high
  // Zero selects Domination. Positive targets keep the original save format.
  int citiesToWin;
  bool get domination => citiesToWin == 0;
  String abundance; // low | medium | high
  /// 'pick': players take turns choosing territories; 'deal': random deal.
  String selection;
  MapChoice map;
  String seed;
  Settings({
    this.level = 2,
    this.chance = 'medium',
    this.citiesToWin = 3,
    this.abundance = 'medium',
    this.selection = 'pick',
    MapChoice? map,
    this.seed = 'SEED',
  }) : map = map ?? MapChoice();
  Settings copy() => Settings(level: level, chance: chance, citiesToWin: citiesToWin, abundance: abundance, selection: selection, map: map.copy(), seed: seed);
  Map<String, Object?> toJson() => {
    'level': level,
    'chance': chance,
    'citiesToWin': citiesToWin,
    'abundance': abundance,
    'selection': selection,
    'map': map.toJson(),
    'seed': seed,
  };
  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    level: j['level'] as int,
    chance: j['chance'] as String,
    citiesToWin: j['citiesToWin'] as int,
    abundance: j['abundance'] as String,
    selection: j['selection'] as String,
    map: MapChoice.fromJson(j['map'] as Map<String, dynamic>),
    seed: j['seed'] as String,
  );
}

// Per seat, independent of the game's rules level. Old saves use Strategic.
int _aiDepth(Map<String, dynamic> j) => switch (j['aiDepth']) {
  1 => 1,
  3 => 3,
  _ => 2,
};

enum Personality { balanced, builder, rival }

Personality _personality(Map<String, dynamic> j) => Personality.values.where((v) => v.name == j['personality']).firstOrNull ?? Personality.balanced;

class PlayerSetup {
  String name;
  int color;
  bool ai;
  int aiDepth;
  Personality personality;
  PlayerSetup(this.name, this.color, this.ai, {this.personality = Personality.balanced, this.aiDepth = 2});
  Map<String, Object?> toJson() => {
    'name': name,
    'color': color,
    'ai': ai,
    if (personality != Personality.balanced) 'personality': personality.name,
    if (aiDepth != 2) 'aiDepth': aiDepth,
  };
  factory PlayerSetup.fromJson(Map<String, dynamic> j) =>
      PlayerSetup(j['name'] as String, j['color'] as int, j['ai'] as bool, personality: _personality(j), aiDepth: _aiDepth(j));
}

class Player {
  final int id;
  String name;
  int color;
  bool ai;
  int aiDepth;
  Personality personality;
  bool alive;
  Stock stock;

  /// Territory holding this player's stockpile, or -1 when it must be placed.
  int stockpile;
  Player({
    required this.id,
    required this.name,
    required this.color,
    required this.ai,
    this.personality = Personality.balanced,
    this.aiDepth = 2,
    this.alive = true,
    Stock? stock,
    this.stockpile = -1,
  }) : stock = stock ?? Stock();
  Player copy() =>
      Player(id: id, name: name, color: color, ai: ai, personality: personality, aiDepth: aiDepth, alive: alive, stock: stock.copy(), stockpile: stockpile);
  Map<String, Object?> toJson() => {
    'name': name,
    'color': color,
    'ai': ai,
    if (personality != Personality.balanced) 'personality': personality.name,
    if (aiDepth != 2) 'aiDepth': aiDepth,
    'id': id,
    'alive': alive,
    'stock': stock.toJson(),
    'stockpile': stockpile,
  };
  factory Player.fromJson(Map<String, dynamic> j) => Player(
    id: j['id'] as int,
    name: j['name'] as String,
    color: j['color'] as int,
    ai: j['ai'] as bool,
    personality: _personality(j),
    aiDepth: _aiDepth(j),
    alive: j['alive'] as bool,
    stock: Stock.fromJson(j['stock'] as Map<String, dynamic>),
    stockpile: j['stockpile'] as int,
  );
}

class TerritoryState {
  int owner; // -1 = nobody
  String? site; // gold | iron | coal | timber | horses
  bool horse, weapon, city, catapult;

  /// One entry per boat, holding the id of the sea it floats on.
  List<int> boats;
  TerritoryState({this.owner = -1, this.site, this.horse = false, this.weapon = false, this.city = false, this.catapult = false, List<int>? boats})
    : boats = boats ?? [];
  TerritoryState copy() => TerritoryState(owner: owner, site: site, horse: horse, weapon: weapon, city: city, catapult: catapult, boats: List.of(boats));
  Map<String, Object?> toJson() => {
    'owner': owner,
    'site': site,
    'horse': horse,
    'weapon': weapon,
    'city': city,
    if (catapult) 'catapult': true,
    'boats': boats,
  };
  factory TerritoryState.fromJson(Map<String, dynamic> j) => TerritoryState(
    owner: j['owner'] as int,
    site: j['site'] as String?,
    horse: j['horse'] as bool,
    weapon: j['weapon'] as bool,
    city: j['city'] as bool,
    catapult: j['catapult'] == true,
    boats: List<int>.from(j['boats'] as List),
  );
}

/// Units brought into an attack (one force per attack, as in the original).
/// kind 'horse': from, via?, weaponFrom?; 'weapon': from; 'boat': from, sea, horse, weapon.
class Force {
  final String kind;
  final int from;
  final int? via;
  final int? weaponFrom;
  final int? sea;
  final bool horse;
  final bool weapon, catapult;
  const Force(this.kind, this.from, {this.via, this.weaponFrom, this.sea, this.horse = false, this.weapon = false, this.catapult = false});
  Map<String, Object?> toJson() => switch (kind) {
    'horse' => {'kind': kind, 'from': from, if (via != null) 'via': via, if (weaponFrom != null) 'weaponFrom': weaponFrom},
    'weapon' || 'catapult' => {'kind': kind, 'from': from},
    _ => {'kind': kind, 'from': from, 'sea': sea, 'horse': horse, 'weapon': weapon, if (catapult) 'catapult': true},
  };
  factory Force.fromJson(Map<String, dynamic> j) => Force(
    j['kind'] as String,
    j['from'] as int,
    via: j['via'] as int?,
    weaponFrom: j['weaponFrom'] as int?,
    sea: j['sea'] as int?,
    horse: j['horse'] == true,
    weapon: j['weapon'] == true,
    catapult: j['catapult'] == true,
  );
}

/// kind 'stockpile': to; 'weapon': from, to; 'horse': from, via?, to, weaponFrom?;
/// 'boat': from, sea, to, horse, weapon.
class Move {
  final String kind;
  final int from;
  final int to;
  final int? via;
  final int? weaponFrom;
  final int? sea;
  final bool horse;
  final bool weapon, catapult;
  const Move(
    this.kind, {
    this.from = -1,
    required this.to,
    this.via,
    this.weaponFrom,
    this.sea,
    this.horse = false,
    this.weapon = false,
    this.catapult = false,
  });
  Map<String, Object?> toJson() => switch (kind) {
    'stockpile' => {'kind': kind, 'to': to},
    'weapon' || 'catapult' => {'kind': kind, 'from': from, 'to': to},
    'horse' => {'kind': kind, 'from': from, if (via != null) 'via': via, 'to': to, if (weaponFrom != null) 'weaponFrom': weaponFrom},
    _ => {'kind': kind, 'from': from, 'sea': sea, 'to': to, 'horse': horse, 'weapon': weapon, if (catapult) 'catapult': true},
  };
  factory Move.fromJson(Map<String, dynamic> j) => Move(
    j['kind'] as String,
    from: (j['from'] as int?) ?? -1,
    to: j['to'] as int,
    via: j['via'] as int?,
    weaponFrom: j['weaponFrom'] as int?,
    sea: j['sea'] as int?,
    horse: j['horse'] == true,
    weapon: j['weapon'] == true,
    catapult: j['catapult'] == true,
  );
}

class Ally {
  final int player;
  final int strength;
  String? side; // attacker | defender | neutral, null while deciding
  Ally(this.player, this.strength, [this.side]);
  Ally copy() => Ally(player, strength, side);
  Map<String, Object?> toJson() => {'player': player, 'strength': strength, 'side': side};
  factory Ally.fromJson(Map<String, dynamic> j) => Ally(j['player'] as int, j['strength'] as int, j['side'] as String?);
}

class AttackPlan {
  final int target;
  final int defender;
  final Force? force;

  /// Third parties with force bearing on the target, and their choices.
  List<Ally> allies;
  AttackPlan(this.target, this.defender, this.force, this.allies);
  AttackPlan copy() => AttackPlan(target, defender, force, [for (final a in allies) a.copy()]);
  Map<String, Object?> toJson() => {
    'target': target,
    'defender': defender,
    'force': force?.toJson(),
    'allies': [for (final a in allies) a.toJson()],
  };
  factory AttackPlan.fromJson(Map<String, dynamic> j) => AttackPlan(
    j['target'] as int,
    j['defender'] as int,
    j['force'] == null ? null : Force.fromJson(j['force'] as Map<String, dynamic>),
    [for (final a in j['allies'] as List) Ally.fromJson(a as Map<String, dynamic>)],
  );
}

class TradeOffer {
  final int id, from, to;
  final Stock give, get;

  /// Offers sent to several lords at once share a group; the first acceptance withdraws the rest.
  final int? group;
  TradeOffer(this.id, this.from, this.to, this.give, this.get, [this.group]);
  TradeOffer copy() => TradeOffer(id, from, to, give.copy(), get.copy(), group);
  Map<String, Object?> toJson() => {'id': id, 'from': from, 'to': to, 'give': give.toJson(), 'get': get.toJson(), if (group != null) 'group': group};
  factory TradeOffer.fromJson(Map<String, dynamic> j) => TradeOffer(
    j['id'] as int,
    j['from'] as int,
    j['to'] as int,
    Stock.fromJson(j['give'] as Map<String, dynamic>),
    Stock.fromJson(j['get'] as Map<String, dynamic>),
    j['group'] as int?,
  );
}

/// One thing that happened. Which fields are set depends on `kind`, as in
/// the web version's GameEvent union.
class GameEvent {
  final String kind;
  final Map<String, Object?> data;
  const GameEvent(this.kind, this.data);
  Object? operator [](String k) => data[k];
  int i(String k) => data[k] as int;
  String? s(String k) => data[k] as String?;
  bool b(String k) => data[k] == true;
  Stock? stock(String k) => data[k] as Stock?;
  Force? get force => data['force'] as Force?;
  Move? get move => data['move'] as Move?;
  Map<String, Object?> toJson() => {
    'kind': kind,
    for (final e in data.entries)
      if (e.value != null) e.key: _json(e.value),
  };
  static Object? _json(Object? v) => switch (v) {
    Stock s => s.toJson(),
    Force f => f.toJson(),
    Move m => m.toJson(),
    _ => v,
  };
  factory GameEvent.fromJson(Map<String, dynamic> j) {
    final data = <String, Object?>{};
    for (final e in j.entries) {
      if (e.key == 'kind') continue;
      data[e.key] = switch (e.key) {
        'give' || 'get' || 'looted' => Stock.fromJson(e.value as Map<String, dynamic>),
        'force' => e.value == null ? null : Force.fromJson(e.value as Map<String, dynamic>),
        'move' => Move.fromJson(e.value as Map<String, dynamic>),
        'odds' => (e.value as num).toDouble(),
        _ => e.value,
      };
    }
    return GameEvent(j['kind'] as String, data);
  }
}

class LoggedEvent {
  final int n, year;
  final GameEvent event;
  const LoggedEvent(this.n, this.year, this.event);
  Map<String, Object?> toJson() => {'n': n, 'year': year, 'event': event.toJson()};
  factory LoggedEvent.fromJson(Map<String, dynamic> j) => LoggedEvent(j['n'] as int, j['year'] as int, GameEvent.fromJson(j['event'] as Map<String, dynamic>));
}

class ConquestState {
  int attacksLeft;
  bool usedStockpileMove;
  bool firedCatapult;
  AttackPlan? plan;
  ConquestState([this.attacksLeft = 0, this.usedStockpileMove = false, this.plan, this.firedCatapult = false]);
  ConquestState copy() => ConquestState(attacksLeft, usedStockpileMove, plan?.copy(), firedCatapult);
  Map<String, Object?> toJson() => {
    'attacksLeft': attacksLeft,
    'usedStockpileMove': usedStockpileMove,
    if (firedCatapult) 'firedCatapult': true,
    'plan': plan?.toJson(),
  };
  factory ConquestState.fromJson(Map<String, dynamic> j) => ConquestState(
    j['attacksLeft'] as int,
    j['usedStockpileMove'] as bool,
    j['plan'] == null ? null : AttackPlan.fromJson(j['plan'] as Map<String, dynamic>),
    j['firedCatapult'] == true,
  );
}

class TradeState {
  List<TradeOffer> offers;
  List<int> ready;
  int nextId;
  TradeState([List<TradeOffer>? offers, List<int>? ready, this.nextId = 1]) : offers = offers ?? [], ready = ready ?? [];
  TradeState copy() => TradeState([for (final o in offers) o.copy()], List.of(ready), nextId);
  Map<String, Object?> toJson() => {
    'offers': [for (final o in offers) o.toJson()],
    'ready': ready,
    'nextId': nextId,
  };
  factory TradeState.fromJson(Map<String, dynamic> j) =>
      TradeState([for (final o in j['offers'] as List) TradeOffer.fromJson(o as Map<String, dynamic>)], List<int>.from(j['ready'] as List), j['nextId'] as int);
}

class GameState {
  final Settings settings;

  /// Shared between copies: the map never changes during a game.
  final MapData map;
  int seed;
  List<Player> players;
  List<TerritoryState> territories;
  int year;

  /// Turn order for this year; rotates by one every year.
  List<int> order;
  String phase; // select | development | production | trade | shipment | conquest | over
  /// Index into `order` for turn-based phases.
  int turn;

  /// Production: players that still need to place a stockpile.
  List<int> placing;
  ConquestState conquest;
  TradeState trade;
  int winner;

  /// Recent events, oldest first; `n` increases forever.
  List<LoggedEvent> log;
  int eventCount;

  /// Bumped on every successful action.
  int version;

  GameState({
    required this.settings,
    required this.map,
    required this.seed,
    required this.players,
    required this.territories,
    this.year = 1,
    required this.order,
    this.phase = 'select',
    this.turn = 0,
    List<int>? placing,
    ConquestState? conquest,
    TradeState? trade,
    this.winner = -1,
    List<LoggedEvent>? log,
    this.eventCount = 0,
    this.version = 0,
  }) : placing = placing ?? [],
       conquest = conquest ?? ConquestState(),
       trade = trade ?? TradeState(),
       log = log ?? [];

  GameState copy() => GameState(
    settings: settings,
    map: map,
    seed: seed,
    players: [for (final p in players) p.copy()],
    territories: [for (final t in territories) t.copy()],
    year: year,
    order: List.of(order),
    phase: phase,
    turn: turn,
    placing: List.of(placing),
    conquest: conquest.copy(),
    trade: trade.copy(),
    winner: winner,
    // Logged events are never changed once written.
    log: List.of(log),
    eventCount: eventCount,
    version: version,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'settings': settings.toJson(),
    'map': map.toJson(),
    'seed': seed,
    'players': [for (final p in players) p.toJson()],
    'territories': [for (final t in territories) t.toJson()],
    'year': year,
    'order': order,
    'phase': phase,
    'turn': turn,
    'placing': placing,
    'conquest': conquest.toJson(),
    'trade': trade.toJson(),
    'winner': winner,
    'log': [for (final e in log) e.toJson()],
    'eventCount': eventCount,
    'version': version,
  };

  factory GameState.fromJson(Map<String, dynamic> j) {
    final state = GameState(
      settings: Settings.fromJson(j['settings'] as Map<String, dynamic>),
      map: MapData.fromJson(j['map'] as Map<String, dynamic>),
      seed: j['seed'] as int,
      players: [for (final p in j['players'] as List) Player.fromJson(p as Map<String, dynamic>)],
      territories: [for (final t in j['territories'] as List) TerritoryState.fromJson(t as Map<String, dynamic>)],
      year: j['year'] as int,
      order: List<int>.from(j['order'] as List),
      phase: j['phase'] as String,
      turn: j['turn'] as int,
      placing: List<int>.from(j['placing'] as List),
      conquest: ConquestState.fromJson(j['conquest'] as Map<String, dynamic>),
      trade: TradeState.fromJson(j['trade'] as Map<String, dynamic>),
      winner: j['winner'] as int,
      log: [for (final e in j['log'] as List) LoggedEvent.fromJson(e as Map<String, dynamic>)],
      eventCount: j['eventCount'] as int,
      version: j['version'] as int,
    );
    // Build 7 stored the purchase on the lord rather than on a map tile.
    if (state.settings.domination) {
      for (final p in state.players) {
        if ((j['players'] as List)[p.id]['catapult'] != true) continue;
        final t = p.stockpile;
        final lands = state.territories;
        final home = t >= 0 && t < lands.length && lands[t].owner == p.id ? t : lands.indexWhere((x) => x.owner == p.id);
        if (home >= 0) lands[home].catapult = true;
      }
    }
    return state;
  }
}

/// What a lord does. Which fields are set depends on `type`, as in the web
/// version's Action union.
class Action {
  final String type;
  final int player;
  final int? territory;
  final String? item;
  final String? pay;
  final int? sea;
  final List<int>? to;
  final Stock? give, get;
  final int? offer;
  final bool? accept;
  final bool? ready;
  final Move? move;
  final int? target;
  final Force? force;
  final String? side;
  final bool? ai;
  const Action(
    this.type,
    this.player, {
    this.territory,
    this.item,
    this.pay,
    this.sea,
    this.to,
    this.give,
    this.get,
    this.offer,
    this.accept,
    this.ready,
    this.move,
    this.target,
    this.force,
    this.side,
    this.ai,
  });
  @override
  String toString() => '$type($player)';

  /// As the web game sends it: its fields by type (`moveStockpile` names its
  /// land `to`), with nothing that type doesn't use.
  Map<String, Object?> toJson() => {
    'type': type,
    'player': player,
    if (type == 'moveStockpile') 'to': territory else if (territory != null) 'territory': territory,
    'item': ?item,
    'pay': ?pay,
    'sea': ?sea,
    if (type == 'offer') 'to': to,
    'give': ?give?.toJson(),
    'get': ?get?.toJson(),
    'offer': ?offer,
    'accept': ?accept,
    'ready': ?ready,
    'move': ?move?.toJson(),
    'target': ?target,
    if (type == 'plan') 'force': force?.toJson(),
    'side': ?side,
    'ai': ?ai,
  };

  factory Action.fromJson(Map<String, dynamic> j) {
    final type = j['type'] as String;
    final to = j['to'];
    Stock? stock(Object? x) => x == null ? null : Stock.fromJson(x as Map<String, dynamic>);
    return Action(
      type,
      j['player'] as int,
      territory: type == 'moveStockpile' ? to as int? : j['territory'] as int?,
      item: j['item'] as String?,
      pay: j['pay'] as String?,
      sea: j['sea'] as int?,
      to: type == 'offer' ? (to is List ? [for (final t in to) t as int] : [if (to != null) to as int]) : null,
      give: stock(j['give']),
      get: stock(j['get']),
      offer: j['offer'] as int?,
      accept: j['accept'] as bool?,
      ready: j['ready'] as bool?,
      move: j['move'] == null ? null : Move.fromJson(j['move'] as Map<String, dynamic>),
      target: j['target'] as int?,
      force: j['force'] == null ? null : Force.fromJson(j['force'] as Map<String, dynamic>),
      side: j['side'] as String?,
      ai: j['ai'] as bool?,
    );
  }
}

class LordColor {
  final String name;
  final int fill, dark;
  const LordColor(this.name, this.fill, this.dark);
}

const colors = [
  LordColor('Red', 0xffef5b5b, 0xff8f2530),
  LordColor('Blue', 0xff4fa8ec, 0xff1d4f86),
  LordColor('Green', 0xff63c96a, 0xff24683a),
  LordColor('Yellow', 0xfff4cd4c, 0xff8a6a12),
  LordColor('Purple', 0xffa786f2, 0xff4e3496),
  LordColor('Orange', 0xffff9433, 0xffc0560a),
  LordColor('Teal', 0xff35cfb0, 0xff11695d),
];

final maxPlayers = colors.length;
