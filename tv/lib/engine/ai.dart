// Deterministic policy. Score the current position and local follow-ups
// without sampling future rolls. Keep src/engine/ai.ts in sync.

import 'dart:math' as math;

import 'rng.dart';
import 'rules.dart';
import 'types.dart';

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

int _leader(GameState s) {
  var best = -1;
  var score = -1;
  for (final q in s.players) {
    if (!q.alive) continue;
    final v = cityCount(s, q.id) * 10 + territoriesOf(s, q.id).length;
    if (v > score) {
      score = v;
      best = q.id;
    }
  }
  return best;
}

Action? chooseAction(GameState s, int p) {
  if (!actors(s).contains(p)) return null;
  Action? tryIt(Action? a) => a != null && tryApply(s, a).error == null ? a : null;
  if (s.placing.contains(p) || needsStockpile(s, p)) return Action('placeStockpile', p, territory: _safest(s, p));
  switch (s.phase) {
    case 'select':
      return _pick(s, p);
    case 'production':
      return Action('placeStockpile', p, territory: _safest(s, p));
    case 'development':
      return tryIt(_develop(s, p)) ?? Action('done', p);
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
      if (s.conquest.attacksLeft <= 0) return Action('done', p);
      return tryIt(_conquer(s, p)) ?? Action('done', p);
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

Action? _develop(GameState s, int p) {
  final items = affordable(s, p);
  final stock = s.players[p].stock;
  final mine = territoriesOf(s, p);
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
      v -= math.max(0, _threat(s, p, t) + 2) * 0.6;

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
    final t = mine.where((x) => canPlace(s, p, 'boat', x)).firstOrNull;
    if (t != null) return Action('build', p, item: 'boat', territory: t, pay: 'goods');
  }
  return null;
}

Action? _ship(GameState s, int p) {
  final now = s.players[p].stockpile;
  final best = _safest(s, p);
  if (now < 0) return Action('ship', p, move: Move('stockpile', to: best));
  if (best != now && _threat(s, p, now) > _threat(s, p, best) + 1) {
    return Action('ship', p, move: Move('stockpile', to: best));
  }
  return null;
}

List<Force?> _forcesFor(GameState s, int p, int target) {
  final out = <Force?>[null];
  final T = s.territories;
  bool own(int t) => T[t].owner == p;
  for (final via in neighbors(s, target)) {
    if (!own(via)) continue;
    if (s.conquest.attacksLeft > 1 && T[via].weapon && !T[target].weapon) out.add(Force('weapon', via));
    for (final from in neighbors(s, via)) {
      if (from == target || !own(from) || !T[from].horse || adjacent(s, from, target)) continue;
      out.add(Force('horse', from, via: via, weaponFrom: T[from].weapon ? from : (T[via].weapon ? via : null)));
    }
  }
  if (s.settings.level >= 3) {
    final seas = info(s).territories[target].seas;
    for (var from = 0; from < T.length; from++) {
      final t = T[from];
      if (!own(from)) continue;
      for (final sea in t.boats.toSet()) {
        if (!seas.contains(sea) || freeBerths(s, target, sea) <= 0) continue;
        // Cargo from a land bordering the target already counts; carry it only from farther away.
        final far = !adjacent(s, from, target);
        out.add(Force('boat', from, sea: sea, horse: far && t.horse, weapon: far && t.weapon));
      }
    }
  }
  return out;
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

// Resolve the first capture on a private board. Evaluate the second
// move with the actual new routes, including transported units.
double _followUp(GameState s, int p, int target, Force? force, Set<int> tried) {
  final after = s.copy();
  after.conquest.attacksLeft--;
  occupy(after, p, target, force);
  var best = 0.0;
  for (final n in neighbors(after, target)) {
    final next = after.territories[n];
    if (next.owner == p || tried.contains(n)) continue;
    final previous = winOdds(s, bearing(s, p, n), defense(s, n));
    if (previous == 1) continue;
    final d = defense(after, n);
    var odds = 0.0;
    for (final f in _forcesFor(after, p, n)) {
      odds = math.max(odds, winOdds(after, attackStrength(after, p, n, f), d));
      if (odds == 1) break;
    }
    final loot = next.owner >= 0 && after.players[next.owner].stockpile == n ? math.min(10, after.players[next.owner].stock.total) : 0;
    best = math.max(best, (odds - previous) * (2 + 1.5 * _valueOf(s, n) + (next.city ? 13 : 0) + loot));
  }
  // Discount an exposed foothold that could immediately change hands.
  final danger = _threat(after, p, target);
  final t = after.territories[target];
  return best - (danger >= 0 ? 0.4 : 0.0) * (1 + _valueOf(s, target) + (t.city ? 6 : 0));
}

Action? _conquer(GameState s, int p) {
  final T = s.territories;
  Action? best;
  var bestScore = 0.4;
  // An uncertain attack can still be withdrawn after neighbors choose.
  final threshold = s.settings.chance == 'high' ? 0.2 : 0.25;
  final canFollow = s.conquest.attacksLeft > 1;
  final lead = _leader(s);
  // Never ask the same neighbors about the same land twice in one turn.
  final tried = _triedThisPhase(s, p);
  for (var target = 0; target < T.length; target++) {
    final t = T[target];
    if (t.owner == p || tried.contains(target)) continue;
    final touching = neighbors(s, target).any((n) => T[n].owner == p);
    if (!touching && s.settings.level < 3) continue;

    for (final force in _forcesFor(s, p, target)) {
      if (!touching && force?.kind != 'boat') continue;
      final pv = previewAttack(s, p, target, force);
      if (!pv.possible) continue;
      // Forecast computer votes only in close threshold contests.
      // A human can still choose either side when asked.
      final alone = winOdds(s, pv.attack, pv.defense);
      var odds = alone;
      if (s.settings.chance == 'high') {
        odds = (2 * alone + pv.best + pv.worst) / 4;
      } else if (pv.best != pv.worst) {
        var attack = pv.attack, def = pv.defense;
        for (final ally in pv.allies) {
          if (!s.players[ally.player].ai) continue;
          final side = _allySide(s, ally.player, target, t.owner);
          if (side == 'attacker') attack += ally.strength;
          if (side == 'defender') def += ally.strength;
        }
        odds = (3 * winOdds(s, attack, def) + alone) / 4;
      }
      if (odds < threshold) continue;
      var value = 1 + _valueOf(s, target) * 2.5 + (t.city ? 14 : 0) + (t.weapon ? 7 : 0) + (t.horse ? 3 : 0) + t.boats.length;
      if (t.owner >= 0 && s.players[t.owner].stockpile == target) {
        value += s.players[t.owner].stock.total * 1.2 + 2;
      }
      if (t.owner == lead) value += 1.5;
      if (canFollow) value += _followUp(s, p, target, force, tried);
      // High chance favors collecting reliable gains over repeated long shots.
      if (s.settings.chance == 'high') value += 5;
      if (t.owner < 0) value -= 0.5;
      // A loss costs the force and any remaining attack. Strict comparison
      // keeps the original iteration order on ties, without sorting a list.
      final risk = force == null
          ? 0
          : force.kind == 'boat'
          ? 2 + (force.horse ? 1 : 0) + (force.weapon ? 2 : 0)
          : 1 + (force.weaponFrom != null ? 2 : 0);
      final score = value * odds - (1 - odds) * (risk + (canFollow ? 0.7 : 0.0));
      if (score > bestScore) {
        bestScore = score;
        best = Action('plan', p, target: target, force: force);
      }
    }
  }
  if (best != null) return best;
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
