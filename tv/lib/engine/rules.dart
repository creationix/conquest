// Conquest rules, ported from src/engine/rules.ts. The mechanics follow the
// 1986 game Lords of Conquest (Electronic Arts), as described in its manual.
//
// `apply` validates an action, changes a copy of the state and returns it.

import 'dart:math' as math;

import 'classic.dart';
import 'deal.dart';
import 'map.dart';
import 'rng.dart';
import 'types.dart';

class RuleError implements Exception {
  final String message;
  RuleError(this.message);
  @override
  String toString() => message;
}

Never fail(String msg) => throw RuleError(msg);

MapInfo info(GameState s) => analyze(s.map);

// ---------------------------------------------------------------------------
// Costs

class Recipe {
  final String pay; // gold | goods
  final Stock cost;
  const Recipe(this.pay, this.cost);
}

List<Recipe> recipes(int level, String item) {
  final out = <Recipe>[];
  if (item == 'weapon') {
    out.add(Recipe('gold', Stock(2)));
    if (level >= 2) out.add(Recipe('goods', Stock(0, 1, 1)));
  } else if (item == 'city') {
    out.add(Recipe('gold', Stock(4)));
    if (level >= 2) out.add(Recipe('goods', Stock(1, 1, 1, 1)));
  } else if (item == 'boat' && level >= 3) {
    out.add(Recipe('gold', Stock(3)));
    out.add(Recipe('goods', Stock(0, 0, 0, 3)));
  }
  return out;
}

bool canPay(Stock stock, Stock cost) => goods.every((g) => stock[g] >= cost[g]);

// ---------------------------------------------------------------------------
// Queries

const catapultCost = 8;
const shotCost = 3;

// Most expensive piece first, then defensive value for ordinary pieces.
List<String> shotOptions(TerritoryState t) => [
  if (t.catapult) 'catapult',
  if (t.weapon) 'weapon',
  if (t.city) 'city',
  if (t.boats.isNotEmpty) 'boat',
  if (t.horse) 'horse',
];
String? catapultHit(TerritoryState t) => shotOptions(t).firstOrNull;

// Spend the most plentiful goods first, keeping gold for flexible purchases
// when amounts tie. The UI previews this same deterministic payment.
Stock catapultPayment(Stock stock, int price) {
  if (stock.total < price) fail('Not enough goods');
  final cost = Stock();
  for (var i = 0; i < price; i++) {
    final g = goods.reduce((a, b) => stock[a] - cost[a] > stock[b] - cost[b] ? a : b);
    cost[g]++;
  }
  return cost;
}

void _payCatapult(Stock stock, int price) {
  final cost = catapultPayment(stock, price);
  for (final g in goods) {
    stock[g] -= cost[g];
  }
}

// Distance between map icons, including open water. Retain the origin in
// the shot event since ownership can change before a client animates it.
const catapultRange = 14;
Map<int, int> catapultTargets(GameState s, int p) {
  if (!s.settings.domination ||
      s.phase != 'conquest' ||
      currentPlayer(s) != p ||
      s.conquest.plan != null ||
      s.conquest.firedCatapult ||
      s.players[p].stock.total < shotCost) {
    return {};
  }
  final mine = territoriesOf(s, p).where((id) => s.territories[id].catapult).toList();
  if (mine.isEmpty) return {};
  final origins = <int, int>{};
  for (final from in mine) {
    for (final t in targetsFrom(s, p, from)) {
      final previous = origins[t];
      if (previous == null || _distanceSquared(s, from, t) < _distanceSquared(s, previous, t)) origins[t] = from;
    }
  }
  return origins;
}

// Also used before spending goods or committing a shipment.
List<int> targetsFrom(GameState s, int p, int from) => [
  for (var t = 0; t < s.territories.length; t++)
    if (s.territories[t].owner >= 0 && !owns(s, p, t) && catapultHit(s.territories[t]) != null && _distanceSquared(s, from, t) <= catapultRange * catapultRange)
      t,
];

int _distanceSquared(GameState s, int from, int t) {
  final map = info(s).territories;
  final (x, y) = cellXY(s.map, map[t].anchor);
  final (a, b) = cellXY(s.map, map[from].anchor);
  return (a - x) * (a - x) + (b - y) * (b - y);
}

bool owns(GameState s, int p, int t) => t >= 0 && t < s.territories.length && s.territories[t].owner == p;
List<int> neighbors(GameState s, int t) => info(s).territories[t].neighbors;
bool adjacent(GameState s, int a, int b) => neighbors(s, a).contains(b);

/// How many boats can berth at territory `t` on sea `sea`.
int berths(GameState s, int t, int sea) => info(s).territories[t].coast[sea]?.length ?? 0;

int freeBerths(GameState s, int t, int sea) => berths(s, t, sea) - s.territories[t].boats.where((b) => b == sea).length;

int unitPoints(TerritoryState t) => (t.horse ? 1 : 0) + (t.city ? 2 : 0) + (t.weapon ? 3 : 0);

/// Force a player bears on `target` from their own bordering territories.
int bearing(GameState s, int player, int target) {
  var total = 0;
  for (final n in neighbors(s, target)) {
    final t = s.territories[n];
    if (t.owner == player) total += 1 + unitPoints(t);
  }
  return total;
}

int defense(GameState s, int target) {
  final t = s.territories[target];
  if (t.owner < 0) {
    // Unclaimed land defends with itself and its unclaimed neighbors.
    return 1 + neighbors(s, target).where((n) => s.territories[n].owner < 0).length;
  }
  return 1 + unitPoints(t) + 2 * t.boats.length + bearing(s, t.owner, target);
}

/// Extra points a brought force adds (units next to the target already count).
int forceBonus(GameState s, int target, Force? force) {
  if (force == null) return 0;
  bool near(int t) => adjacent(s, t, target);
  if (force.kind == 'weapon' || force.kind == 'catapult') return 0;
  if (force.kind == 'horse') {
    var bonus = near(force.from) ? 0 : 1;
    if (force.weaponFrom != null && !near(force.weaponFrom!)) bonus += 3;
    return bonus;
  }
  var bonus = 2;
  if (!near(force.from)) bonus += (force.horse ? 1 : 0) + (force.weapon ? 3 : 0);
  return bonus;
}

int attackStrength(GameState s, int player, int target, Force? force) => bearing(s, player, target) + forceBonus(s, target, force);

/// Chance the attacker wins with the given totals, under the game's chance level.
double winOdds(GameState s, int attack, int def) => oddsFor(s.settings.chance, attack, def);

double oddsFor(String chance, int attack, int def) {
  switch (chance) {
    case 'low':
      return attack >= def ? 1 : 0;
    case 'medium':
      return attack > def ? 1 : (attack == def ? 0.5 : 0);
    default:
      return attack / (attack + def);
  }
}

int currentPlayer(GameState s) {
  if (s.phase == 'select' || s.phase == 'development' || s.phase == 'shipment' || s.phase == 'conquest') {
    return s.turn < s.order.length ? s.order[s.turn] : -1;
  }
  return -1;
}

/// Players who may act right now.
List<int> actors(GameState s) {
  switch (s.phase) {
    case 'select':
    case 'development':
    case 'shipment':
      return [currentPlayer(s)];
    case 'production':
      return List.of(s.placing);
    case 'trade':
      return [
        for (final p in s.players)
          if (p.alive && !s.trade.ready.contains(p.id)) p.id,
      ];
    case 'conquest':
      final plan = s.conquest.plan;
      return [
        currentPlayer(s),
        if (plan != null)
          for (final a in plan.allies)
            if (a.side == null) a.player,
      ];
    default:
      return [];
  }
}

/// Does a city double this territory's production? A city doubles gold, iron,
/// coal and timber in its own land and in its owner's bordering lands.
bool isDoubled(GameState s, int t) {
  if (t < 0 || t >= s.territories.length) return false;
  final ts = s.territories[t];
  if (ts.owner < 0 || ts.site == null || ts.site == 'horses') return false;
  return ts.city || neighbors(s, t).any((n) => s.territories[n].owner == ts.owner && s.territories[n].city);
}

/// Holding goods but no stockpile to keep them in.
bool _homeless(GameState s, int p) {
  if (p < 0 || p >= s.players.length) return false;
  final player = s.players[p];
  return player.alive && player.stockpile < 0 && !player.stock.isEmpty && territoriesOf(s, p).isNotEmpty;
}

/// A lord whose stockpile was captured places a new one at the start of their
/// next turn. It is free: it does not use up a move or an attack.
bool needsStockpile(GameState s, int p) {
  if (s.phase != 'development' && s.phase != 'shipment' && s.phase != 'conquest') return false;
  // E.g. goods received in a trade after the stockpile was captured.
  return currentPlayer(s) == p && _homeless(s, p);
}

List<int> territoriesOf(GameState s, int p) => [
  for (var i = 0; i < s.territories.length; i++)
    if (s.territories[i].owner == p) i,
];

int cityCount(GameState s, int p) => s.territories.where((t) => t.owner == p && t.city).length;

/// Can this territory hold a new item of this kind?
bool canPlace(GameState s, int p, String item, int t, [int? sea]) {
  if (t < 0 || t >= s.territories.length) return false;
  final ts = s.territories[t];
  if (ts.owner != p) return false;
  if (item == 'catapult') return s.settings.domination && !ts.catapult;
  if (item == 'weapon') return !ts.weapon;
  if (item == 'city') return !ts.city;
  if (s.settings.level < 3) return false;
  if (sea == null) return info(s).territories[t].seas.any((x) => freeBerths(s, t, x) > 0);
  return freeBerths(s, t, sea) > 0;
}

List<String> affordable(GameState s, int p) {
  final stock = s.players[p].stock;
  final out = <String>[];
  for (final item in const ['city', 'weapon', 'boat']) {
    if (!recipes(s.settings.level, item).any((r) => canPay(stock, r.cost))) continue;
    if (!territoriesOf(s, p).any((t) => canPlace(s, p, item, t))) continue;
    out.add(item);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Setup

const mapSizes = {
  'small': (width: 30, height: 20, territories: 24),
  'medium': (width: 36, height: 24, territories: 34),
  'large': (width: 44, height: 28, territories: 46),
};

const _water = {'low': 0.72, 'medium': 0.62, 'high': 0.52};
const _abundance = {'low': 0.34, 'medium': 0.48, 'high': 0.62};

/// Where new game seeds come from (tests make it predictable).
math.Random seedRandom = math.Random();

String randomSeed() {
  const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  final r = seedRandom;
  return String.fromCharCodes([for (var i = 0; i < 6; i++) chars.codeUnitAt(r.nextInt(chars.length))]);
}

Settings defaultSettings() => Settings(seed: randomSeed());

MapData buildMap(Settings settings, Rng rng) {
  if (settings.map.kind == 'classic') return fromLegacy('Classic', classicMap);
  final size = mapSizes[settings.map.size]!;
  return generateMap(
    rng,
    width: size.width,
    height: size.height,
    territories: size.territories,
    land: _water[settings.map.water]!,
    connected: settings.level < 3,
  );
}

List<String?> distributeSites(Settings settings, MapData map, Rng rng) {
  final n = analyze(map).territories.length;
  final count = math.max(4, jsRound(n * _abundance[settings.abundance]!));
  final kinds = settings.level == 1 ? const ['gold', 'horses'] : const ['gold', 'horses', 'iron', 'coal', 'timber'];
  final sites = List<String?>.filled(n, null);
  final pool = [for (var i = 0; i < count; i++) kinds[i % kinds.length]];
  final slots = rng.shuffle([for (var i = 0; i < n; i++) i]);
  for (var i = 0; i < pool.length; i++) {
    sites[slots[i]] = pool[i];
  }
  return sites;
}

/// The map and resource sites a game with these settings will have.
(MapData, List<String?>) previewMap(Settings settings) {
  final rng = Rng(hashSeed(settings.seed));
  final map = buildMap(settings, rng);
  return (map, distributeSites(settings, map, rng));
}

GameState createGame(Settings settings, List<PlayerSetup> setups) {
  if (setups.length < 2) fail('Need at least two players');
  final rng = Rng(hashSeed(settings.seed));
  final map = buildMap(settings, rng);
  final sites = distributeSites(settings, map, rng);
  final order = rng.shuffle([for (var i = 0; i < setups.length; i++) i]);
  final s = GameState(
    settings: settings,
    map: map,
    seed: rng.state,
    players: [
      for (var id = 0; id < setups.length; id++)
        Player(id: id, name: setups[id].name, color: setups[id].color, ai: setups[id].ai, aiDepth: setups[id].aiDepth, personality: setups[id].personality),
    ],
    territories: [for (final site in sites) TerritoryState(site: site)],
    order: order,
  );
  if (settings.selection == 'deal') {
    // A fair deal: even resources, connected realms (see deal.dart).
    final owners = _random(s, (r) => smartDeal(analyze(map), sites, order, r));
    for (var t = 0; t < owners.length; t++) {
      s.territories[t].owner = owners[t];
    }
    _emit(s, const GameEvent('deal', {}));
    _beginPhase(s, 'production');
  } else {
    _emit(s, const GameEvent('phase', {'phase': 'select'}));
  }
  return s;
}

// ---------------------------------------------------------------------------
// Internals

void _emit(GameState s, GameEvent event) {
  s.log.add(LoggedEvent(s.eventCount++, s.year, event));
  if (s.log.length > 300) s.log.removeRange(0, s.log.length - 300);
}

T _random<T>(GameState s, T Function(Rng) fn) {
  final rng = Rng(s.seed);
  final out = fn(rng);
  s.seed = rng.state;
  return out;
}

List<Player> _alive(GameState s) => s.players.where((p) => p.alive).toList();

List<String> _phasesFor(int year) =>
    year == 1 ? const ['production', 'trade', 'shipment', 'conquest'] : const ['development', 'production', 'trade', 'shipment', 'conquest'];

/// Move `turn` to the first living player at or after index `from`.
bool _seekTurn(GameState s, int from) {
  for (var i = from; i < s.order.length; i++) {
    if (s.players[s.order[i]].alive) {
      s.turn = i;
      return true;
    }
  }
  return false;
}

bool _chanceSkip(GameState s, String phase) {
  if (s.settings.chance == 'low') return false;
  if (phase == 'production' && s.year == 1) return false;
  return _random(s, (r) => r.chance(0.25));
}

void _beginPhase(GameState s, String phase) {
  if (s.phase == 'over') return;
  s.phase = phase;
  s.turn = 0;
  switch (phase) {
    case 'development':
      _emit(s, GameEvent('phase', {'phase': phase}));
      _startDevelopmentTurn(s, 0);
    case 'production':
      if (_chanceSkip(s, phase)) {
        _emit(s, GameEvent('phase', {'phase': phase, 'skipped': true}));
        return _nextPhase(s);
      }
      _emit(s, GameEvent('phase', {'phase': phase}));
      // Produce first; then any lord holding goods without a stockpile
      // chooses where to keep them (as in the original, right after the
      // first production).
      _produce(s);
      s.placing = s.order.where((p) => _homeless(s, p)).toList();
      if (s.placing.isEmpty) return _nextPhase(s);
    case 'trade':
      // Two lords have no one else to deal with; at Beginner, gold is the only good.
      if (_alive(s).length < 3 || s.settings.level == 1) return _nextPhase(s);
      if (_chanceSkip(s, phase)) {
        _emit(s, GameEvent('phase', {'phase': phase, 'skipped': true}));
        return _nextPhase(s);
      }
      _emit(s, GameEvent('phase', {'phase': phase}));
      s.trade = TradeState([], [], s.trade.nextId);
    case 'shipment':
      if (_chanceSkip(s, phase)) {
        _emit(s, GameEvent('phase', {'phase': phase, 'skipped': true}));
        return _nextPhase(s);
      }
      _emit(s, GameEvent('phase', {'phase': phase}));
      if (!_seekTurn(s, 0)) _nextPhase(s);
    case 'conquest':
      _emit(s, GameEvent('phase', {'phase': phase}));
      if (!_seekTurn(s, 0)) return _nextPhase(s);
      s.conquest = ConquestState(2, false, null);
  }
}

/// Every living lord gets a development turn, even with nothing to spend.
void _startDevelopmentTurn(GameState s, int from) {
  if (!_seekTurn(s, from)) _nextPhase(s);
}

void _nextPhase(GameState s) {
  if (s.phase == 'over') return;
  final list = _phasesFor(s.year);
  final i = list.indexOf(s.phase);
  if (s.phase == 'select' || i < 0) return _beginPhase(s, list[0]);
  if (i + 1 < list.length) return _beginPhase(s, list[i + 1]);
  _endYear(s);
}

void _endYear(GameState s) {
  final target = s.settings.citiesToWin;
  if (target > 0) {
    final counts = [for (final p in _alive(s)) (p: p.id, c: cityCount(s, p.id))];
    final best = counts.map((x) => x.c).reduce(math.max);
    final leaders = counts.where((x) => x.c == best).toList();
    if (best >= target && leaders.length == 1) {
      return _finish(s, leaders[0].p, '$best cities at the end of year ${s.year}');
    }
  }
  s.year++;
  // The first player moves to the end of the line each year.
  s.order.add(s.order.removeAt(0));
  _emit(s, GameEvent('year', {'year': s.year}));
  _beginPhase(s, 'development');
}

void _finish(GameState s, int winner, String reason) {
  s.winner = winner;
  s.phase = 'over';
  s.conquest.plan = null;
  _emit(s, GameEvent('win', {'player': winner, 'reason': reason}));
}

void _advanceTurn(GameState s) {
  if (s.phase == 'development') return _startDevelopmentTurn(s, s.turn + 1);
  if (s.phase == 'conquest') s.conquest = ConquestState(2, false, null);
  if (!_seekTurn(s, s.turn + 1)) _nextPhase(s);
}

void _produce(GameState s) {
  final terr = s.territories;
  final map = info(s);
  for (var id = 0; id < terr.length; id++) {
    final t = terr[id];
    if (t.owner < 0 || t.site == null || t.site == 'horses') continue;
    final owner = s.players[t.owner];
    final amount = isDoubled(s, id) ? 2 : 1;
    owner.stock[t.site!] += amount;
    _emit(s, GameEvent('produce', {'player': t.owner, 'territory': id, 'good': t.site, 'amount': amount}));
  }
  // Horses: each pasture breeds one horse; it stays home if there is room,
  // otherwise it wanders to the nearest horse-free land of the same owner.
  for (var id = 0; id < terr.length; id++) {
    final t = terr[id];
    if (t.owner < 0 || t.site != 'horses') continue;
    var spot = -1;
    if (!t.horse) {
      spot = id;
    } else {
      final seen = {id};
      var frontier = [id];
      while (frontier.isNotEmpty && spot < 0) {
        final next = <int>[];
        for (final f in frontier) {
          for (final n in map.territories[f].neighbors) {
            if (seen.contains(n) || terr[n].owner != t.owner) continue;
            seen.add(n);
            next.add(n);
          }
        }
        final open = next.where((n) => !terr[n].horse).toList();
        if (open.isNotEmpty) spot = _random(s, (r) => r.pick(open));
        frontier = next;
      }
    }
    if (spot >= 0) {
      terr[spot].horse = true;
      _emit(s, GameEvent('horse', {'player': t.owner, 'territory': spot}));
    }
  }
}

Stock _loot(GameState s, int from, int to) {
  final a = s.players[from];
  final b = s.players[to];
  final taken = a.stock.copy();
  for (final g in goods) {
    b.stock[g] += a.stock[g];
    a.stock[g] = 0;
  }
  a.stockpile = -1;
  return taken;
}

void _checkElimination(GameState s, int p) {
  if (p < 0 || !s.players[p].alive) return;
  if (territoriesOf(s, p).isNotEmpty) return;
  _eliminate(s, p);
}

void _eliminate(GameState s, int p) {
  final player = s.players[p];
  player.alive = false;
  player.stock = Stock();
  player.stockpile = -1;
  s.placing = s.placing.where((x) => x != p).toList();
  s.trade.offers = s.trade.offers.where((o) => o.from != p && o.to != p).toList();
  s.trade.ready = s.trade.ready.where((x) => x != p).toList();
  _emit(s, GameEvent('eliminated', {'player': p}));
  final left = _alive(s);
  if (left.length == 1) _finish(s, left[0].id, 'last lord standing');
}

// ---------------------------------------------------------------------------
// Validation of forces and moves

void _validateForce(GameState s, int p, int target, Force force) {
  final T = s.territories;
  bool own(int t) => owns(s, p, t);
  if (force.catapult && force.kind != 'boat') fail('Only a boat can carry a catapult');
  if (force.kind == 'catapult' || force.catapult) {
    if (!s.settings.domination || !own(force.from) || !T[force.from].catapult || T[target].catapult) fail('Cannot bring that catapult');
    if (force.kind == 'catapult') {
      if (!adjacent(s, force.from, target)) fail('Catapults move one territory');
      return;
    }
    if (force.horse || force.weapon) fail('A catapult fills the boat');
  }
  if (force.kind == 'weapon') {
    if (!own(force.from) || !T[force.from].weapon) fail('No weapon there');
    if (!adjacent(s, force.from, target)) fail('A weapon can only move into a bordering territory');
    return;
  }
  if (force.kind == 'horse') {
    if (!own(force.from) || !T[force.from].horse) fail('No horse there');
    if (force.via != null) {
      if (!own(force.via!)) fail('Horses can only ride through your own land');
      if (!adjacent(s, force.from, force.via!) || !adjacent(s, force.via!, target)) fail('That horse is too far away');
    } else if (!adjacent(s, force.from, target)) {
      fail('That horse is too far away');
    }
    if (force.weaponFrom != null) {
      if (force.weaponFrom != force.from && force.weaponFrom != force.via) fail('The horse must pass the weapon');
      if (!T[force.weaponFrom!].weapon) fail('No weapon there');
    }
    return;
  }
  if (s.settings.level < 3) fail('Boats are not used at this level');
  if (!own(force.from) || !T[force.from].boats.contains(force.sea)) fail('No boat there');
  if (!info(s).territories[target].seas.contains(force.sea)) fail('That boat cannot reach the target');
  if (freeBerths(s, target, force.sea!) <= 0) fail('No free coastline to land on');
  if (force.horse && !T[force.from].horse) fail('No horse to carry');
  if (force.weapon && !T[force.from].weapon) fail('No weapon to carry');
}

void validateMove(GameState s, int p, Move move) {
  final T = s.territories;
  bool own(int t) => owns(s, p, t);
  if (move.catapult && move.kind != 'boat') fail('Only a boat can carry a catapult');
  if (move.kind == 'catapult' || move.catapult) {
    if (!s.settings.domination || !own(move.from) || !T[move.from].catapult || !own(move.to) || T[move.to].catapult) fail('Cannot move that catapult');
    if (move.kind == 'catapult') {
      if (!adjacent(s, move.from, move.to)) fail('Catapults move one territory');
      return;
    }
    if (move.horse || move.weapon || s.settings.level < 3) fail('A catapult needs a boat to itself');
  }
  if (move.kind == 'stockpile') {
    if (!own(move.to)) fail('Choose one of your territories');
    if (s.players[p].stockpile == move.to) fail('Your stockpile is already there');
    return;
  }
  if (s.settings.level < 4 && !move.catapult) fail('Only the stockpile can be shipped below Expert level');
  if (move.kind == 'weapon') {
    if (!own(move.from) || !T[move.from].weapon) fail('No weapon there');
    if (!own(move.to) || !adjacent(s, move.from, move.to)) fail('Weapons move one territory');
    if (T[move.to].weapon) fail('Only one weapon per territory');
    return;
  }
  if (move.kind == 'horse') {
    if (!own(move.from) || !T[move.from].horse) fail('No horse there');
    if (!own(move.to) || move.to == move.from) fail('Choose one of your territories');
    if (move.via != null) {
      if (!own(move.via!) || !adjacent(s, move.from, move.via!) || !adjacent(s, move.via!, move.to)) fail('Horses move up to two territories');
    } else if (!adjacent(s, move.from, move.to)) {
      fail('Horses move up to two territories');
    }
    if (T[move.to].horse) fail('Only one horse per territory');
    if (move.weaponFrom != null) {
      if (move.weaponFrom != move.from && move.weaponFrom != move.via) fail('The horse must pass the weapon');
      if (!T[move.weaponFrom!].weapon) fail('No weapon there');
      if (T[move.to].weapon) fail('Only one weapon per territory');
    }
    return;
  }
  if (!own(move.from) || !T[move.from].boats.contains(move.sea)) fail('No boat there');
  if (!own(move.to) || move.to == move.from) fail('Choose one of your territories');
  if (!info(s).territories[move.to].seas.contains(move.sea)) fail('Boats stay on their own body of water');
  if (freeBerths(s, move.to, move.sea!) <= 0) fail('No free coastline there');
  if (move.horse && (!T[move.from].horse || T[move.to].horse)) fail('Cannot carry that horse');
  if (move.weapon && (!T[move.from].weapon || T[move.to].weapon)) fail('Cannot carry that weapon');
}

void _doMove(GameState s, int p, Move move) {
  final T = s.territories;
  if (move.kind == 'catapult' || move.catapult) {
    T[move.from].catapult = false;
    T[move.to].catapult = true;
    if (move.kind == 'catapult') return;
  }
  if (move.kind == 'stockpile') {
    s.players[p].stockpile = move.to;
  } else if (move.kind == 'weapon') {
    T[move.from].weapon = false;
    T[move.to].weapon = true;
  } else if (move.kind == 'horse') {
    T[move.from].horse = false;
    T[move.to].horse = true;
    if (move.weaponFrom != null) {
      T[move.weaponFrom!].weapon = false;
      T[move.to].weapon = true;
    }
  } else {
    T[move.from].boats.remove(move.sea);
    T[move.to].boats.add(move.sea!);
    if (move.horse) {
      T[move.from].horse = false;
      T[move.to].horse = true;
    }
    if (move.weapon) {
      T[move.from].weapon = false;
      T[move.to].weapon = true;
    }
  }
}

// ---------------------------------------------------------------------------
// Attacks

class AttackPreview {
  final int attack, defense;

  /// Strength of every third party that could join.
  final List<({int player, int strength})> allies;

  /// Best and worst case with allies.
  final double best, worst;
  bool get possible => best > 0;
  const AttackPreview(this.attack, this.defense, this.allies, this.best, this.worst);
}

AttackPreview previewAttack(GameState s, int p, int target, Force? force) {
  final attack = attackStrength(s, p, target, force);
  final def = defense(s, target);
  final defender = s.territories[target].owner;
  final allies = [
    for (final x in s.players)
      if (x.alive && x.id != p && x.id != defender) (player: x.id, strength: bearing(s, x.id, target)),
  ].where((x) => x.strength > 0).toList();
  final sum = allies.fold<int>(0, (n, a) => n + a.strength);
  return AttackPreview(attack, def, allies, winOdds(s, attack + sum, def), winOdds(s, attack, def + sum));
}

void _planAttack(GameState s, int p, int target, Force? force) {
  final T = s.territories;
  if (target < 0 || target >= T.length) fail('No such territory');
  if (T[target].owner == p) fail('You already own that territory');
  if (force != null) _validateForce(s, p, target, force);
  final touching = neighbors(s, target).any((n) => T[n].owner == p);
  if (!touching && force?.kind != 'boat') fail('You need a bordering territory or a boat');
  final pv = previewAttack(s, p, target, force);
  if (!pv.possible) fail('Attack will fail!');
  // Ask third parties only when their choice could change the outcome.
  final matters = pv.best != pv.worst;
  s.conquest.plan = AttackPlan(target, T[target].owner, force, matters ? [for (final a in pv.allies) Ally(a.player, a.strength)] : []);
}

// Apply just the board changes of a successful capture, also used on scratch boards by the AI.
void occupy(GameState s, int p, int target, Force? force) {
  final T = s.territories, t = T[target];
  t.owner = p;
  if (force != null) {
    if (force.kind == 'catapult' || force.catapult) {
      T[force.from].catapult = false;
      t.catapult = true;
      if (force.kind == 'catapult') return;
    }
    if (force.kind == 'weapon') {
      T[force.from].weapon = false;
      t.weapon = true;
    } else if (force.kind == 'horse') {
      T[force.from].horse = false;
      t.horse = true;
      if (force.weaponFrom != null) {
        T[force.weaponFrom!].weapon = false;
        t.weapon = true;
      }
    } else {
      T[force.from].boats.remove(force.sea);
      t.boats.add(force.sea!);
      if (force.horse) {
        T[force.from].horse = false;
        t.horse = true;
      }
      if (force.weapon) {
        T[force.from].weapon = false;
        t.weapon = true;
      }
    }
  }
}

void _resolveAttack(GameState s, int p) {
  final plan = s.conquest.plan;
  if (plan == null) fail('Plan an attack first');
  if (plan.allies.any((a) => a.side == null)) fail('Waiting for allies to decide');
  final T = s.territories;
  final target = plan.target;
  var attack = attackStrength(s, p, target, plan.force);
  var def = defense(s, target);
  for (final a in plan.allies) {
    if (a.side == 'attacker') attack += a.strength;
    if (a.side == 'defender') def += a.strength;
  }
  final odds = winOdds(s, attack, def);
  s.conquest.plan = null;
  if (odds <= 0) {
    // The allies tipped the balance: the attack is called off before any
    // fighting, nothing is lost, but the attack is used up.
    _emit(s, GameEvent('pass', {'player': p, 'reason': 'The allies tipped the balance, so the attack was called off.', 'target': target}));
    s.conquest.attacksLeft--;
    return;
  }
  final won = odds >= 1 ? true : _random(s, (r) => r.next() < odds);
  final defender = plan.defender;
  final force = plan.force;
  Stock? looted;
  if (won) {
    if (defender >= 0 && s.players[defender].stockpile == target) {
      looted = _loot(s, defender, p);
      if (s.players[p].stockpile < 0) s.players[p].stockpile = target;
    }
    occupy(s, p, target, force);
  } else if (force != null) {
    // Repulsed: everything brought into the attack is lost.
    if (force.catapult) T[force.from].catapult = false;
    if (force.kind == 'catapult') {
      T[force.from].catapult = false;
    } else if (force.kind == 'weapon') {
      T[force.from].weapon = false;
    } else if (force.kind == 'horse') {
      T[force.from].horse = false;
      if (force.weaponFrom != null) T[force.weaponFrom!].weapon = false;
    } else {
      T[force.from].boats.remove(force.sea);
      if (force.horse) T[force.from].horse = false;
      if (force.weapon) T[force.from].weapon = false;
    }
  }
  _emit(
    s,
    GameEvent('battle', {
      'attacker': p,
      'defender': defender,
      'target': target,
      'force': force,
      'attack': attack,
      'defense': def,
      'won': won,
      'odds': odds,
      'looted': looted,
    }),
  );
  if (won) _checkElimination(s, defender);
  if (s.phase == 'over') return;
  s.conquest.attacksLeft = won ? s.conquest.attacksLeft - 1 : 0;
  // The lord's turn continues until they end it, even with no attacks left,
  // so they can look over the map and the odds first.
}

// ---------------------------------------------------------------------------
// Reducer

GameState apply(GameState state, Action action) {
  final s = state.copy();
  final p = action.player;
  if (p < 0 || p >= s.players.length) fail('Unknown player');
  final player = s.players[p];
  if (s.phase == 'over') fail('The game is over');
  if (action.type == 'setAi') {
    if (!player.alive) fail('That lord is out of the game');
    if (player.ai == action.ai) fail(action.ai! ? 'Already played by the computer' : 'Already played by a person');
    player.ai = action.ai!;
    _emit(
      s,
      GameEvent('pass', {'player': p, 'reason': action.ai! ? '${player.name} is now played by the computer.' : '${player.name} is back in human hands.'}),
    );
    s.version++;
    return s;
  }
  if (action.type == 'resign') {
    if (!player.alive) fail('Already out');
    final wasCurrent = currentPlayer(s) == p;
    for (final t in s.territories) {
      if (t.owner == p) {
        t
          ..owner = -1
          ..horse = false
          ..weapon = false
          ..catapult = false
          ..city = false
          ..boats = [];
      }
    }
    if (s.conquest.plan?.defender == p) s.conquest.plan = null;
    _eliminate(s, p);
    if (s.phase != 'over') {
      s.conquest.plan?.allies = s.conquest.plan!.allies.where((a) => a.player != p).toList();
      if (wasCurrent) {
        if (s.phase == 'select') {
          if (!_seekTurn(s, s.turn + 1) && !_seekTurn(s, 0)) _nextPhase(s);
        } else {
          _advanceTurn(s);
        }
      } else if (s.phase == 'production' && s.placing.isEmpty) {
        _nextPhase(s);
      } else if (s.phase == 'trade') {
        _maybeEndTrade(s);
      }
    }
    s.version++;
    return s;
  }
  if (!player.alive) fail('You are out of the game');
  if (!actors(s).contains(p)) fail('Not your turn');
  if (needsStockpile(s, p) && action.type != 'placeStockpile') fail('First choose where to keep your new stockpile');

  switch (action.type) {
    case 'pick':
      if (s.phase != 'select') fail('Not choosing territories now');
      final tid = action.territory ?? -1;
      if (tid < 0 || tid >= s.territories.length || s.territories[tid].owner != -1) fail('That territory is taken');
      s.territories[tid].owner = p;
      _emit(s, GameEvent('pick', {'player': p, 'territory': tid}));
      // Next living player; at the start of each round, stop when there are
      // not enough territories left for everyone (leftovers stay unclaimed).
      if (!_seekTurn(s, s.turn + 1)) {
        final free = s.territories.where((x) => x.owner == -1).length;
        if (free < _alive(s).length || free == 0) {
          _nextPhase(s);
        } else {
          _seekTurn(s, 0);
        }
      }
    case 'placeStockpile':
      final midTurn = needsStockpile(s, p);
      if (!midTurn && !(s.phase == 'production' && s.placing.contains(p))) fail('You already have a stockpile');
      if (!owns(s, p, action.territory ?? -1)) fail('Choose one of your territories');
      player.stockpile = action.territory!;
      s.placing = s.placing.where((x) => x != p).toList();
      _emit(s, GameEvent('stockpile', {'player': p, 'territory': action.territory}));
      // Mid-turn placement is free: the turn simply carries on.
      // Production already ran; once everyone has placed, move on.
      if (s.phase == 'production' && s.placing.isEmpty) _nextPhase(s);
    case 'buildCatapult':
      final t = action.territory ?? -1;
      if (s.phase != 'development' || !canPlace(s, p, 'catapult', t)) fail('Cannot build a catapult now');
      _payCatapult(player.stock, catapultCost);
      s.territories[t].catapult = true;
      _emit(s, GameEvent('catapult', {'player': p, 'territory': t}));
    case 'fireCatapult':
      final target = action.target ?? -1;
      final origin = catapultTargets(s, p)[target];
      if (origin == null) fail('Cannot fire there');
      final land = s.territories[target];
      final options = shotOptions(land);
      final hit = action.item ?? options.first;
      if (!options.contains(hit)) fail('That piece is not here');
      _payCatapult(player.stock, shotCost);
      switch (hit) {
        case 'catapult':
          land.catapult = false;
        case 'weapon':
          land.weapon = false;
        case 'city':
          land.city = false;
        case 'boat':
          land.boats.removeLast();
        case 'horse':
          land.horse = false;
      }
      s.conquest.firedCatapult = true;
      _emit(s, GameEvent('shot', {'player': p, 'from': origin, 'target': target, 'defender': land.owner, 'item': hit}));
    case 'build':
      if (s.phase != 'development') fail('Building happens during development');
      final item = action.item ?? '';
      final recipe = recipes(s.settings.level, item).where((r) => r.pay == action.pay).firstOrNull;
      if (recipe == null) fail('You cannot build that');
      if (!canPay(player.stock, recipe.cost)) fail('Not enough resources');
      final tid = action.territory ?? -1;
      if (!canPlace(s, p, item, tid, action.sea)) fail('You cannot place that there');
      final t = s.territories[tid];
      var sea = action.sea;
      if (item == 'boat') {
        sea ??= info(s).territories[tid].seas.firstWhere((x) => freeBerths(s, tid, x) > 0);
        t.boats.add(sea);
      } else if (item == 'weapon') {
        t.weapon = true;
      } else {
        t.city = true;
      }
      for (final g in goods) {
        player.stock[g] -= recipe.cost[g];
      }
      _emit(s, GameEvent('build', {'player': p, 'item': item, 'territory': tid, 'sea': sea}));
    case 'done':
      if (s.phase != 'development' && s.phase != 'shipment' && s.phase != 'conquest' && s.phase != 'select') fail('Nothing to finish');
      if (s.phase == 'select') fail('Pick a territory');
      if (s.phase == 'conquest' && s.conquest.plan != null) fail('Cancel or launch your attack first');
      if (s.phase == 'shipment') _emit(s, GameEvent('pass', {'player': p, 'reason': 'no shipment'}));
      _advanceTurn(s);
    case 'offer':
      if (s.phase != 'trade') fail('Not trading now');
      final targets = <int>[];
      for (final t in action.to ?? const <int>[]) {
        if (!targets.contains(t)) targets.add(t);
      }
      if (targets.isEmpty) fail('Choose another player');
      for (final t in targets) {
        if (t < 0 || t >= s.players.length || !s.players[t].alive || t == p) fail('Choose another player');
      }
      final give = action.give, get = action.get;
      if (give == null || get == null || goods.any((g) => give[g] < 0 || get[g] < 0)) fail('Bad trade');
      if (!canPay(player.stock, give)) fail('You do not have that much');
      if (give.isEmpty && get.isEmpty) fail('Empty trade');
      final group = targets.length > 1 ? s.trade.nextId : null;
      for (final t in targets) {
        s.trade.offers.add(TradeOffer(s.trade.nextId++, p, t, give.copy(), get.copy(), group));
        _emit(s, GameEvent('offer', {'from': p, 'to': t, 'give': give.copy(), 'get': get.copy()}));
      }
      s.trade.ready = s.trade.ready.where((x) => x != p && !targets.contains(x)).toList();
    case 'respond':
      if (s.phase != 'trade') fail('Not trading now');
      final i = s.trade.offers.indexWhere((o) => o.id == action.offer);
      if (i < 0 || s.trade.offers[i].to != p) fail('No such offer');
      final offer = s.trade.offers.removeAt(i);
      if (action.accept == true) {
        final a = s.players[offer.from];
        if (!canPay(a.stock, offer.give)) fail('${a.name} no longer has those goods');
        if (!canPay(player.stock, offer.get)) fail('You do not have that much');
        for (final g in goods) {
          a.stock[g] += offer.get[g] - offer.give[g];
          player.stock[g] += offer.give[g] - offer.get[g];
        }
        _emit(s, GameEvent('trade', {'from': offer.from, 'to': p, 'give': offer.give, 'get': offer.get}));
        // The same offer sent to others is now taken: withdraw the rest of its group.
        if (offer.group != null) s.trade.offers = s.trade.offers.where((o) => o.group != offer.group).toList();
      } else {
        _emit(s, GameEvent('declined', {'from': offer.from, 'to': p}));
      }
    case 'withdraw':
      if (s.phase != 'trade') fail('Not trading now');
      final i = s.trade.offers.indexWhere((o) => o.id == action.offer && o.from == p);
      if (i < 0) fail('No such offer');
      s.trade.offers.removeAt(i);
    case 'ready':
      if (s.phase != 'trade') fail('Not trading now');
      s.trade.ready = s.trade.ready.where((x) => x != p).toList();
      if (action.ready == true) s.trade.ready.add(p);
      _maybeEndTrade(s);
    case 'ship':
      if (s.phase != 'shipment') fail('Not shipping now');
      validateMove(s, p, action.move!);
      _doMove(s, p, action.move!);
      _emit(s, GameEvent('ship', {'player': p, 'move': action.move}));
      _advanceTurn(s);
    case 'plan':
      if (s.phase != 'conquest' || currentPlayer(s) != p) fail('Not your attack');
      if (s.conquest.attacksLeft <= 0) fail('No attacks left this turn');
      if (s.conquest.plan?.allies.any((a) => a.side != null) ?? false) fail('Allies have already chosen sides');
      _planAttack(s, p, action.target ?? -1, action.force);
    case 'ally':
      final plan = s.conquest.plan;
      final entry = plan?.allies.where((a) => a.player == p).firstOrNull;
      if (plan == null || entry == null || entry.side != null) fail('Nothing to decide');
      if (!const ['attacker', 'defender', 'neutral'].contains(action.side)) fail('Bad choice');
      entry.side = action.side;
    case 'attack':
      if (s.phase != 'conquest' || currentPlayer(s) != p) fail('Not your attack');
      _resolveAttack(s, p);
    case 'cancel':
      if (s.phase != 'conquest' || currentPlayer(s) != p) fail('Not your attack');
      // Logged quietly (no reason), so computer lords remember what they gave up on.
      if (s.conquest.plan != null) _emit(s, GameEvent('pass', {'player': p, 'reason': '', 'target': s.conquest.plan!.target}));
      s.conquest.plan = null;
    case 'moveStockpile':
      if (s.phase != 'conquest' || currentPlayer(s) != p) fail('Not your turn');
      if (s.conquest.plan != null) fail('Cancel your attack first');
      if (s.conquest.usedStockpileMove) fail('You already moved your stockpile');
      if (s.conquest.attacksLeft <= 0) fail('No attacks left this turn');
      final to = action.territory ?? -1;
      validateMove(s, p, Move('stockpile', to: to));
      player.stockpile = to;
      s.conquest.usedStockpileMove = true;
      _emit(s, GameEvent('ship', {'player': p, 'move': Move('stockpile', to: to)}));
      s.conquest.attacksLeft--;
    default:
      fail('Unknown action');
  }
  s.version++;
  return s;
}

void _maybeEndTrade(GameState s) {
  if (s.phase != 'trade') return;
  if (_alive(s).every((x) => s.trade.ready.contains(x.id))) {
    s.trade.offers = [];
    _nextPhase(s);
  }
}

/// Apply, returning an error message instead of throwing for rule errors.
({GameState state, String? error}) tryApply(GameState state, Action action) {
  try {
    return (state: apply(state, action), error: null);
  } on RuleError catch (e) {
    return (state: state, error: e.message);
  }
}
