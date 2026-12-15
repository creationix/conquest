// Deterministic policy. Score the current position and local follow-ups
// without sampling future rolls. Keep src/engine/ai.ts in sync.

import 'dart:math' as math;

import 'core.dart' as core;
import 'rng.dart';
import 'rules.dart';
import 'types.dart';

part 'board_policy.dart';

const _siteValue = {'gold': 3.2, 'iron': 2.0, 'coal': 2.0, 'timber': 1.6, 'horses': 2.2};

double _valueOf(GameState s, int t) {
  final site = s.territories[t].site;
  if (site == null) return 0;
  if (s.settings.level == 1 && site != 'gold' && site != 'horses') return 0;
  return _siteValue[site] ?? 0;
}

/// How threatened a territory of `p` is: strongest enemy bearing minus its defense.
int _threat(GameState s, int p, int t) {
  var worst = 0;
  for (final q in s.players) {
    if (!q.alive || q.id == p) continue;
    worst = math.max(worst, bearing(s, q.id, t));
  }
  return worst - defense(s, t);
}

Action? chooseAction(GameState s, int p) {
  final depth = s.players[p].aiDepth;
  if (depth == 3) return (s.settings.domination ? _dominationPolicy : _citiesPolicy).choose(s, p);
  return classicAction(s, p, depth: depth == 2 ? 3 : 1);
}

// Keep the training and comparison tools on the original depth mapping.
Action? classicAction(GameState s, int p, {void Function()? planner, int? depth}) {
  depth ??= s.players[p].aiDepth;
  if (!actors(s).contains(p)) return null;
  Action? tryIt(Action? a) => a != null && tryApply(s, a).error == null ? a : null;
  if (s.placing.contains(p) || needsStockpile(s, p)) return Action('placeStockpile', p, territory: _safest(s, p));
  switch (s.phase) {
    case 'select':
      return _pick(s, p);
    case 'production':
      return Action('placeStockpile', p, territory: _safest(s, p));
    case 'development':
      return tryIt(_develop(s, p, depth)) ?? Action('done', p);
    case 'trade':
      final offer = s.trade.offers.where((o) => o.to == p).firstOrNull;
      if (offer != null) {
        return Action(
          'respond',
          p,
          offer: offer.id,
          accept: canPay(s.players[offer.from].stock, offer.give) && _tradeGain(s, s.players[p].stock, offer.give, offer.get) > 0,
        );
      }
      return _proposeTrade(s, p) ?? Action('ready', p, ready: true);
    case 'shipment':
      return tryIt(_ship(s, p)) ?? Action('done', p);
    case 'conquest':
      final plan = s.conquest.plan;
      if (plan != null && currentPlayer(s) != p) return Action('ally', p, side: _allySide(s, p, plan.target, plan.defender));
      if (plan != null) {
        if (plan.allies.any((a) => a.side == null)) return null; // wait for allies
        // Re-check now that neighbors have chosen: back off if it went bad.
        final pv = previewAttack(s, p, plan.target, plan.force);
        var att = pv.attack;
        var def = pv.defense;
        for (final a in plan.allies) {
          if (a.side == 'attacker') att += a.strength;
          if (a.side == 'defender') def += a.strength;
        }
        final threshold = s.settings.chance == 'high' ? 0.2 : 0.5;
        return winOdds(s, att, def) >= threshold ? Action('attack', p) : Action('cancel', p);
      }
      if (s.conquest.attacksLeft <= 0) {
        // The independent Domination action survives a failed or final attack.
        return _siege(s, p) ?? Action('done', p);
      }
      return tryIt(_conquer(s, p, planner, depth)) ?? Action('done', p);
  }
  return null;
}

Action _pick(GameState s, int p) {
  final map = info(s);
  var best = -1;
  var score = double.negativeInfinity;
  for (var id = 0; id < s.territories.length; id++) {
    if (s.territories[id].owner != -1) continue;
    final ns = map.territories[id].neighbors;
    final mine = ns.where((n) => s.territories[n].owner == p).length;
    final enemy = ns.where((n) => s.territories[n].owner >= 0 && s.territories[n].owner != p).length;
    // In a duel every contested border denies the same rival. With
    // more lords favor a compact realm with access to nearby resources.
    final position = s.players.length == 2
        ? mine * 1.5 + enemy * 0.5 + ns.length * 0.35
        : (s.territories[id].site == 'gold' ? 3 : 0) + mine * 2.3 - enemy * 0.6 + ns.length * 0.25 + ns.fold<double>(0, (v, n) => v + _valueOf(s, n) * 0.28);
    final v = _valueOf(s, id) * 2 + position + ((id * 7919 + s.version) % 13) / 40;
    if (v > score) {
      score = v;
      best = id;
    }
  }
  return Action('pick', p, territory: best);
}

int _safest(GameState s, int p) {
  final mine = territoriesOf(s, p);
  var best = mine.isEmpty ? -1 : mine[0];
  var score = double.negativeInfinity;
  for (final t in mine) {
    final v = -_threat(s, p, t) * 2 + defense(s, t) - (s.territories[t].site != null ? 0.5 : 0.0);
    if (v > score) {
      score = v;
      best = t;
    }
  }
  return best;
}

Recipe? _cheapest(GameState s, Stock stock, String item) {
  // Spend ordinary goods before gold, which is the flexible currency.
  final options = recipes(s.settings.level, item).where((r) => canPay(stock, r.cost)).toList();
  sortStable<Recipe>(options, (a, b) => a.cost.gold - b.cost.gold);
  return options.firstOrNull;
}

// Modes match the Encantis fleet operation.
enum _Fleet { ship, timber, gold, reserve }

Action? _fleet(GameState s, int p, _Fleet mode) {
  encodeBoard(s, p, naval: true);
  final w = core.words;
  w[14] = mode.index;
  core.fleet();
  if (w[16] < 0) return null;
  if (mode == _Fleet.ship) {
    return Action(
      'ship',
      p,
      move: Move('boat', from: w[18], to: w[16], sea: w[22], horse: w[21] != 0, weapon: w[20] != 0),
    );
  }
  return Action('build', p, item: 'boat', territory: w[16], sea: w[22], pay: mode == _Fleet.gold ? 'gold' : 'goods');
}

Action? _develop(GameState s, int p, int depth) {
  final stock = s.players[p].stock;
  final mine = territoriesOf(s, p);
  // Preserve the last city purchase and avoid gambling scarce gold.
  if (s.settings.level >= 3 &&
      s.settings.chance != 'high' &&
      (stock.timber >= 3 || stock.gold >= 3) &&
      (s.settings.domination || cityCount(s, p) + 1 < s.settings.citiesToWin)) {
    final boat = _fleet(s, p, stock.timber >= 3 ? _Fleet.timber : _Fleet.gold);
    if (boat != null) return boat;
  }
  if (s.settings.domination) {
    final style = s.players[p].personality;
    final built = mine.any((t) => s.territories[t].catapult);
    // Let cities pay for themselves before saving. A surplus can fund both.
    final savingYear = switch (style) {
      Personality.builder => 14,
      Personality.rival => 8,
      Personality.balanced => 10,
    };
    if (!built && stock.total >= catapultCost && (s.year >= savingYear || stock.total >= catapultCost + 4)) {
      final scores = _coverage(s, p);
      final best = mine.reduce((a, b) => scores[a] >= scores[b] ? a : b);
      return Action('buildCatapult', p, territory: best);
    }
    if (!built && s.year >= savingYear) return null;
    // Builders keep investing. Other lords reserve a shot in the late game.
    if (built && style != Personality.builder && s.year >= savingYear + 4 && stock.total < shotCost + 4) return null;
  }
  final items = affordable(s, p);
  if (items.contains('city')) {
    final r = _cheapest(s, stock, 'city');
    var best = -1;
    var score = double.negativeInfinity;
    // Pastures and sites already covered by a city gain no extra production.
    double yieldGain(int id) => s.territories[id].site == 'horses' || isDoubled(s, id) ? 0 : _valueOf(s, id);
    for (final t in mine) {
      if (!canPlace(s, p, 'city', t)) continue;
      var v = yieldGain(t);
      for (final n in neighbors(s, t)) {
        if (s.territories[n].owner == p) v += yieldGain(n);
      }
      // A new city adds two points to every bordering contest. Look for
      // openings before both sides fill the frontier and lock in a tie.
      final danger = _threat(s, p, t);
      v -= math.max(0, danger + 2) * 0.6;
      // Expert prefers a defensible city over a short-lived production gain.
      if (depth == 3) v -= math.max(-6, danger) + (danger >= 0 ? 7 : 0);

      if (s.settings.chance == 'low') {
        for (final n in neighbors(s, t)) {
          if (s.territories[n].owner == p) continue;
          final a = bearing(s, p, n), d = defense(s, n);
          final pair = a + 2 < d && a + 4 >= d && _cities(stock) >= 2 && neighbors(s, n).any((x) => x != t && canPlace(s, p, 'city', x));
          final gain = pair ? 1.0 : winOdds(s, a + 2, d) - winOdds(s, a, d);
          v += gain * (8 + _valueOf(s, n) + (s.territories[n].city ? 8 : 0));
        }
      }
      if (v > score) {
        score = v;
        best = t;
      }
    }
    if (best >= 0 && r != null) return Action('build', p, item: 'city', territory: best, pay: r.pay);
  }
  // Invest early, but preserve savings when one more city reaches the goal.
  if (items.contains('weapon')) {
    final r = _cheapest(s, stock, 'weapon');
    final cities = cityCount(s, p);
    final save =
        stock.gold < 4 && cities < s.settings.citiesToWin && (cities + 1 == s.settings.citiesToWin || (s.settings.chance == 'high' && mine.length > 3));
    if (r != null && !(r.pay == 'gold' && save)) {
      var best = -1;
      var score = double.negativeInfinity;
      for (final t in mine) {
        if (!canPlace(s, p, 'weapon', t)) continue;
        var v = (_threat(s, p, t) + (s.territories[t].city ? 3 : 0) + (s.players[p].stockpile == t ? 4 : 0)).toDouble();
        if (depth == 3) {
          final d = defense(s, t);
          final a = d + _threat(s, p, t);
          v += (winOdds(s, a, d) - winOdds(s, a, d + 3)) * (s.territories[t].city ? 24 : 10);
        }
        // Prefer borders where the bonus actually changes the odds.
        for (final n in neighbors(s, t)) {
          final o = s.territories[n].owner;
          if (o == p) continue;
          final a = bearing(s, p, n), d = defense(s, n);
          final gain = winOdds(s, a + 3, d) - winOdds(s, a, d);
          v += (gain + 0.15) * (3 + _valueOf(s, n) + (s.territories[n].city ? 6 : 0));
        }
        if (v > score) {
          score = v;
          best = t;
        }
      }
      if (best >= 0) return Action('build', p, item: 'weapon', territory: best, pay: r.pay);
    }
  }
  if (items.contains('boat') && stock.timber >= 3) {
    return _fleet(s, p, _Fleet.reserve);
  }
  return null;
}

// Score positions by the number of rival assets in reach. Favor those
// supporting a frontier, where a shot can open up a regular attack.
List<int> _coverage(GameState s, int p) {
  final scores = List.filled(s.territories.length, 0);
  for (final from in territoriesOf(s, p)) {
    for (final t in targetsFrom(s, p, from)) {
      scores[from] += neighbors(s, t).any((n) => owns(s, p, n)) ? 3 : 1;
    }
  }
  return scores;
}

Move? _relocate(GameState s, int p) {
  final mine = territoriesOf(s, p);
  final pieces = mine.where((id) => s.territories[id].catapult);
  if (pieces.isEmpty) return null;
  final scores = _coverage(s, p);
  Move? best;
  var gain = 0;
  for (final from in pieces) {
    void consider(int to, [int? sea]) {
      if (!owns(s, p, to) || s.territories[to].catapult || scores[to] - scores[from] <= gain) return;
      if (sea != null && freeBerths(s, to, sea) <= 0) return;
      gain = scores[to] - scores[from];
      best = sea == null ? Move('catapult', from: from, to: to) : Move('boat', from: from, to: to, sea: sea, catapult: true);
    }

    for (final to in neighbors(s, from)) {
      consider(to);
    }
    for (final sea in s.territories[from].boats) {
      for (final to in info(s).seas[sea].coast) {
        consider(to, sea);
      }
    }
  }
  return best;
}

Action? _ship(GameState s, int p) {
  final now = s.players[p].stockpile;
  final best = _safest(s, p);
  if (now < 0) return Action('ship', p, move: Move('stockpile', to: best));
  if (best != now && _threat(s, p, now) > _threat(s, p, best) + 1) {
    return Action('ship', p, move: Move('stockpile', to: best));
  }
  if (s.settings.domination) {
    final move = _relocate(s, p);
    if (move != null) return Action('ship', p, move: move);
  }
  if (s.settings.level < 4 || !s.territories.any((t) => t.owner == p && t.boats.isNotEmpty)) return null;
  return _fleet(s, p, _Fleet.ship);
}

/// Lands this lord already attacked or gave up on during this conquest phase.
Set<int> _triedThisPhase(GameState s, int p) {
  final tried = <int>{};
  for (var i = s.log.length - 1; i >= 0; i--) {
    final e = s.log[i].event;
    if (e.kind == 'phase') break;
    if (e.kind == 'battle' && e['attacker'] == p) tried.add(e.i('target'));
    if (e.kind == 'pass' && e['player'] == p && e['target'] != null) tried.add(e.i('target'));
  }
  return tried;
}

// Send one position per decision, never one call per candidate or projected
// move. The core returns the best route. The normal rules still validate it.
void encodeBoard(GameState s, int p, {required bool naval}) {
  final map = info(s);
  final w = core.board(map, s.players.length);
  w[9] = switch (s.settings.chance) {
    'low' => 0,
    'medium' => 1,
    _ => 2,
  };
  w[10] = p;
  w[11] = s.conquest.attacksLeft > 1 ? 1 : 0;
  w[13] = s.settings.level;
  w[23] = s.players[p].aiDepth;
  w[31] = map.seas.length;
  for (final q in s.players) {
    w[2 + q.id] = !q.alive
        ? 0
        : q.ai
        ? 2
        : 1;
  }
  final tried = naval ? null : _triedThisPhase(s, p);
  var cursor = w[15];
  final water = naval || s.settings.level >= 3 && s.territories.any((t) => t.boats.isNotEmpty);
  for (final land in map.territories) {
    final id = land.id, base = core.row(id);
    final t = s.territories[id];
    w[base] = t.owner;
    w[base + 1] = (_valueOf(s, id) * 10).round();
    w[base + 4] = t.horse ? 1 : 0;
    w[base + 5] = t.weapon ? 1 : 0;
    w[base + 6] = t.city ? 1 : 0;
    w[base + 7] = t.boats.length;
    w[base + 8] = t.owner >= 0 && s.players[t.owner].stockpile == id ? s.players[t.owner].stock.total : -1;
    w[base + 9] = (tried?.contains(id) ?? t.catapult) ? 1 : 0;
    w[base + 10] = cursor;
    w[base + 11] = water ? land.seas.length : 0;
    if (!water || land.seas.isEmpty) continue;
    // Keep boat order for exact tie breaking. A newly captured port may
    // launch the second attack even if it had no boats at the start.
    final seas = t.boats.isEmpty ? land.seas : {...t.boats, ...land.seas};
    for (final sea in seas) {
      final count = t.boats.where((b) => b == sea).length;
      w[cursor++] = sea;
      w[cursor++] = berths(s, id, sea) - count;
      w[cursor++] = count;
    }
  }
}

Action? _conquer(GameState s, int p, void Function()? planner, int depth) {
  encodeBoard(s, p, naval: false);
  final w = core.words;
  w[23] = depth;
  if (planner == null) {
    core.plan();
  } else {
    planner();
  }
  final risky = s.settings.chance == 'high' && s.conquest.attacksLeft == 2 && w[16] >= 0 && winOdds(s, bearing(s, p, w[16]), defense(s, w[16])) < 0.55;
  if (w[16] < 0 || risky || (s.settings.domination && s.players[p].personality == Personality.rival)) {
    final shot = _siege(s, p);
    if (shot != null) return shot;
  }
  if (w[16] >= 0) {
    final force = switch (w[17]) {
      0 => null,
      1 => Force('weapon', w[18]),
      2 => Force('horse', w[18], via: w[19], weaponFrom: w[20] < 0 ? null : w[20]),
      3 => Force('boat', w[18], sea: w[22], horse: w[21] != 0, weapon: w[20] >= 0),
      _ => throw StateError('Unknown Encantis route'),
    };
    return Action('plan', p, target: w[16], force: force);
  }
  // Nothing worth attacking: maybe tuck the stockpile somewhere safer.
  final now = s.players[p].stockpile;
  if (!s.conquest.usedStockpileMove && now >= 0) {
    final safe = _safest(s, p);
    if (safe != now && _threat(s, p, now) > 0 && _threat(s, p, safe) < _threat(s, p, now) - 1) {
      return Action('moveStockpile', p, territory: safe);
    }
  }
  return null;
}

/// How far a lord is ahead of everyone else (cities count most).
int _standing(GameState s, int q) => cityCount(s, q) * 10 + territoriesOf(s, q).length;

/// Is this lord clearly ahead of every other lord (not just by a land or two)?
bool _runaway(GameState s, int q) {
  if (q < 0) return false;
  final mine = _standing(s, q);
  final others = [
    for (final x in s.players)
      if (x.alive && x.id != q) _standing(s, x.id),
  ];
  final best = others.isEmpty ? double.negativeInfinity : others.reduce(math.max).toDouble();
  return cityCount(s, q) > 0 && mine >= best + 10 ? true : mine >= best * 1.3 + 3;
}

String _allySide(GameState s, int p, int target, int defender) {
  final attacker = currentPlayer(s);
  // Gang up only on a lord who is clearly running away with the game.
  if (_runaway(s, attacker) && defender >= 0) return 'defender';
  if (_runaway(s, defender)) return 'attacker';
  if (defender < 0) return 'neutral';
  // Otherwise mostly stay out; join in only against a neighbor that
  // threatens us far more than the other side does.
  final mine = territoriesOf(s, p);
  final fromAttacker = mine.fold<int>(0, (n, t) => n + bearing(s, attacker, t));
  final fromDefender = mine.fold<int>(0, (n, t) => n + bearing(s, defender, t));
  if (fromAttacker >= fromDefender + 5) return 'defender';
  if (fromDefender >= fromAttacker + 5) return 'attacker';
  return 'neutral';
}

// Value real build options, including the alternative gold recipes.
// Losing a city to gain a handful of duplicate goods is a poor exchange.
int _cities(Stock st) {
  final bundles = goods.map((g) => st[g]).reduce(math.min);
  return bundles + (st.gold - bundles) ~/ 4;
}

int _tradeGain(GameState s, Stock stock, Stock receive, Stock pay) {
  if (!canPay(stock, pay)) return -1;
  final after = stock.copy();
  for (final g in goods) {
    after[g] += receive[g] - pay[g];
  }
  final cities = _cities(after) - _cities(stock);
  if (cities < 0) return -1;
  int value(Stock st) =>
      st.total * 3 +
      st.gold * 2 +
      goods.where((g) => st[g] > 0).length * 3 +
      (st.iron > 0 && st.coal > 0 ? 4 : 0) +
      (s.settings.level >= 3 && st.timber >= 3 ? 3 : 0);
  return value(after) - value(stock) + cities * 10;
}

Action? _proposeTrade(GameState s, int p) {
  if (s.settings.level < 2) return null;
  // One proposal per sender. Don't make people dismiss a queue of offers,
  // reopen their finished turn or tie up goods already promised elsewhere.
  final contacted = <int>{};
  for (var i = s.log.length - 1; i >= 0; i--) {
    final e = s.log[i].event;
    if (e.kind == 'phase') break;
    if (e.kind != 'offer') continue;
    if (e['from'] == p) return null;
    if (s.players[e.i('from')].ai) contacted.add(e.i('to'));
  }
  final me = s.players[p].stock;
  Action? best;
  var score = 0;
  for (final q in s.players) {
    if (!q.alive || q.id == p || (!q.ai && (contacted.contains(q.id) || s.trade.ready.contains(q.id)))) continue;
    if (s.trade.offers.any((o) => o.from == q.id || o.to == q.id)) continue;
    for (final want in goods) {
      if (q.stock[want] < 2) continue;
      for (final give in goods) {
        if (give == want || me[give] < 2) continue;
        final payment = Stock()..[give] = 1;
        final request = Stock()..[want] = 1;
        final mine = _tradeGain(s, me, request, payment);
        final theirs = _tradeGain(s, q.stock, payment, request);
        if (mine <= 0 || theirs <= 0) continue;
        final rank = 2 * mine + theirs + (q.ai ? 0 : 12);
        if (rank > score) {
          score = rank;
          best = Action('offer', p, to: [q.id], give: payment, get: request);
        }
      }
    }
  }
  return best;
}

/// How long a computer lord waits before its move, so people can follow along.
int paceFor(GameState s) {
  // After a battle, give people time to see what happened.
  final last = s.log.lastOrNull?.event;
  if (last != null && (last.kind == 'battle' || last.kind == 'eliminated')) {
    return last.kind == 'battle' && last['looted'] != null ? 3800 : 2600;
  }
  switch (s.phase) {
    case 'select':
      return 450;
    case 'production':
      return 600;
    case 'trade':
      return 900;
    case 'conquest':
      return s.conquest.plan != null ? 1500 : 1100;
    default:
      return 900;
  }
}

/// One computer move, as the web version's GameHost makes it: the first
/// computer lord who has something to do acts. Falls back to passing so a
/// confused computer never stalls the game. Returns null if no computer acts.
GameState? stepAi(GameState s) => nextAi(s)?.after;

/// The move `stepAi` would make, and the state after it, without committing to it.
({Action action, GameState after})? nextAi(GameState s) {
  if (s.phase == 'over') return null;
  final ai = actors(s).where((p) => p >= 0 && s.players[p].ai && s.players[p].alive);
  for (final p in ai) {
    var action = chooseAction(s, p);
    if (action == null) continue;
    var r = tryApply(s, action);
    if (r.error != null) {
      action = s.phase == 'trade' ? Action('ready', p, ready: true) : Action('done', p);
      r = tryApply(s, action);
      if (r.error != null && s.phase == 'conquest') {
        action = Action('cancel', p);
        r = tryApply(s, action);
      }
    }
    return (action: action, after: r.state);
  }
  return null;
}

Action? _siege(GameState s, int p) {
  // Score the effect on nearby contests, including possible follow-ups.
  var best = -1, bestScore = -1;
  String? piece;
  for (final id in catapultTargets(s, p).keys) {
    final t = s.territories[id];
    for (final hit in shotOptions(t)) {
      final loss = hit == 'catapult'
          ? 0
          : hit == 'weapon'
          ? 3
          : hit == 'horse'
          ? 1
          : 2;
      var score = hit == 'catapult' ? 8 : 0;
      for (final n in [id, if (hit != 'boat') ...neighbors(s, id)]) {
        if (s.territories[n].owner != t.owner) continue;
        final a = bearing(s, p, n);
        if (a == 0) continue;
        final d = defense(s, n);
        final gain = winOdds(s, a, d - loss) - winOdds(s, a, d);
        score += loss + (gain * 100).round();
      }
      if (s.players[p].personality == Personality.rival && hit == 'catapult') score += 150;
      if (score > bestScore) {
        best = id;
        bestScore = score;
        piece = hit;
      }
    }
  }
  if (best >= 0) return Action('fireCatapult', p, target: best, item: piece);
  return null;
}
