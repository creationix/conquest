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
        return Action('respond', p, offer: offer.id, accept: canPay(s.players[offer.from].stock, offer.give) && _judgeTrade(s, p, offer.give, offer.get));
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
    final v = _valueOf(s, id) * 2 + mine * 1.4 - enemy * 0.3 + ns.length * 0.15 + ((id * 7919 + s.version) % 13) / 40;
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
      v -= math.max(0, _threat(s, p, t) + 2) * 0.6;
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

/// Estimate the best second attack unlocked by a capture. The captured
/// land starts supporting us and stops supporting its old owner. Ignore
/// reinforcements and third parties in this estimate. Never stack two bonuses.
double _followUp(GameState s, int p, int target, Set<int> tried) {
  final t = s.territories[target];
  final swing = 1 + unitPoints(t);
  var best = 0.0;
  for (final n in neighbors(s, target)) {
    final next = s.territories[n];
    if (next.owner == p || tried.contains(n)) continue;
    final a = bearing(s, p, n), d = defense(s, n);
    final gain = winOdds(s, a + swing, next.owner == t.owner ? d - swing : d) - winOdds(s, a, d);
    best = math.max(best, gain * (2 + _valueOf(s, n) + (next.city ? 9 : 0)));
  }
  return best;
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
    double? follow;
    for (final force in _forcesFor(s, p, target)) {
      if (!touching && force?.kind != 'boat') continue;
      final pv = previewAttack(s, p, target, force);
      if (!pv.possible) continue;
      // Prefer attacks that work without help. Still consider a favorable alliance.
      final alone = winOdds(s, pv.attack, pv.defense);
      final odds = pv.allies.isEmpty ? alone : (2 * alone + pv.best + pv.worst) / 4;
      if (odds < threshold) continue;
      var value = 1 + _valueOf(s, target) * 1.5 + (t.city ? 14 : 0) + (t.weapon ? 2 : 0) + (t.horse ? 1 : 0) + t.boats.length;
      if (t.owner >= 0 && s.players[t.owner].stockpile == target) {
        value += s.players[t.owner].stock.total * 1.2 + 2;
      }
      if (t.owner == lead) value += 1.5;
      if (canFollow) value += follow ??= _followUp(s, p, target, tried);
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

double _stockValue(Stock st, Stock need) => goods.fold<double>(0, (n, g) => n + st[g] * (g == 'gold' ? 1.4 : 1) * (need[g] > 0 ? 1.3 : 1));

/// At most once per trading phase, offer a trade that helps toward a city:
/// two of something we have plenty of for one of something we lack, to the
/// lord who has the most of it to spare.
Action? _proposeTrade(GameState s, int p) {
  if (s.settings.level < 2) return null;
  // One offer per trading phase: look back to the start of this phase.
  for (var i = s.log.length - 1; i >= 0; i--) {
    final e = s.log[i].event;
    if (e.kind == 'phase') break;
    if (e.kind == 'offer' && e['from'] == p) return null;
  }
  final me = s.players[p].stock;
  final lacking = goods.where((g) => me[g] == 0).toList();
  final spare = goods.where((g) => me[g] >= (g == 'gold' ? 5 : 3)).toList();
  sortStable<String>(spare, (a, b) => me[b] - me[a]);
  if (lacking.isEmpty || spare.isEmpty) return null;
  for (final want in lacking) {
    final partners = s.players.where((q) => q.alive && q.id != p && q.stock[want] >= 2).toList();
    sortStable<Player>(partners, (a, b) => b.stock[want] - a.stock[want]);
    final partner = partners.firstOrNull;
    final give = spare.where((g) => g != want).firstOrNull;
    if (partner == null || give == null) continue;
    final g = Stock();
    final w = Stock();
    g[give] = 2;
    w[want] = 1;
    return Action('offer', p, to: [partner.id], give: g, get: w);
  }
  return null;
}

bool _judgeTrade(GameState s, int p, Stock give, Stock get) {
  final me = s.players[p].stock;
  if (!canPay(me, get)) return false;
  // Value what we lack (towards a city: one of each) a bit higher.
  final need = Stock(me.gold < 1 ? 1 : 0, me.iron < 1 ? 1 : 0, me.coal < 1 ? 1 : 0, me.timber < 1 ? 1 : 0);
  return _stockValue(give, need) >= _stockValue(get, need) * 1.1;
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
