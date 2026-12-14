// Reference policy for tv/lib/engine/ai.dart.
// It reads the same state everyone sees and returns one action at a time.

import {
  actors,
  adjacent,
  affordable,
  bearing,
  canPay,
  canPlace,
  cityCount,
  currentPlayer,
  defense,
  freeBerths,
  info,
  isDoubled,
  needsStockpile,
  neighbors,
  previewAttack,
  recipes,
  territoriesOf,
  tryApply,
  occupy,
  attackStrength,
  winOdds,
} from './rules.ts';
import { GOODS, type Action, type Force, type GameState, type Item, type Side, type Site, type Stock } from './types.ts';

const SITE_VALUE: Record<Site, number> = { gold: 3.2, iron: 2, coal: 2, timber: 1.6, horses: 2.2 };

function siteValue(s: GameState, t: number): number {
  const site = s.territories[t].site;
  if (!site) return 0;
  if (s.settings.level === 1 && !['gold', 'horses'].includes(site)) return 0;
  return SITE_VALUE[site];
}

/** How threatened a territory of `p` is: strongest enemy bearing minus its defense. */
function threat(s: GameState, p: number, t: number): number {
  let worst = 0;
  for (const q of s.players) {
    if (!q.alive || q.id === p) continue;
    worst = Math.max(worst, bearing(s, q.id, t));
  }
  return worst - defense(s, t);
}

function leader(s: GameState): number {
  let best = -1;
  let score = -1;
  for (const q of s.players) {
    if (!q.alive) continue;
    const v = standing(s, q.id);
    if (v > score) {
      score = v;
      best = q.id;
    }
  }
  return best;
}

export function chooseAction(s: GameState, p: number): Action | null {
  if (!actors(s).includes(p)) return null;
  const tryIt = (a: Action | null) => (a && !tryApply(s, a).error ? a : null);
  if (s.placing.includes(p) || needsStockpile(s, p)) return { type: 'placeStockpile', player: p, territory: safest(s, p) };
  switch (s.phase) {
    case 'select':
      return pick(s, p);
    case 'production':
      return { type: 'placeStockpile', player: p, territory: safest(s, p) };
    case 'development':
      return tryIt(develop(s, p)) ?? { type: 'done', player: p };
    case 'trade': {
      const offer = s.trade.offers.find((o) => o.to === p);
      if (offer) return { type: 'respond', player: p, offer: offer.id, accept: canPay(s.players[offer.from].stock, offer.give) && tradeGain(s, s.players[p].stock, offer.give, offer.get) > 0 };
      const proposal = proposeTrade(s, p);
      if (proposal) return proposal;
      return { type: 'ready', player: p, ready: true };
    }
    case 'shipment':
      return tryIt(ship(s, p)) ?? { type: 'done', player: p };
    case 'conquest': {
      const plan = s.conquest.plan;
      if (plan && currentPlayer(s) !== p) return { type: 'ally', player: p, side: allySide(s, p, plan.target, plan.defender) };
      if (plan) {
        if (plan.allies.some((a) => a.side === null)) return null; // wait for allies
        // Re-check now that neighbors have chosen: back off if it went bad.
        const pv = previewAttack(s, p, plan.target, plan.force);
        let att = pv.attack;
        let def = pv.defense;
        for (const a of plan.allies) {
          if (a.side === 'attacker') att += a.strength;
          if (a.side === 'defender') def += a.strength;
        }
        const threshold = s.settings.chance === 'high' ? 0.2 : 0.5;
        return winOdds(s, att, def) >= threshold ? { type: 'attack', player: p } : { type: 'cancel', player: p };
      }
      if (s.conquest.attacksLeft <= 0) return { type: 'done', player: p };
      return tryIt(conquer(s, p)) ?? { type: 'done', player: p };
    }
  }
  return null;
}

function pick(s: GameState, p: number): Action {
  const map = info(s);
  let best = -1;
  let score = -Infinity;
  s.territories.forEach((t, id) => {
    if (t.owner !== -1) return;
    const ns = map.territories[id].neighbors;
    const mine = ns.filter((n) => s.territories[n].owner === p).length;
    const enemy = ns.filter((n) => s.territories[n].owner >= 0 && s.territories[n].owner !== p).length;
    const position = s.players.length === 2
      ? mine * 1.5 + enemy * 0.5 + ns.length * 0.35
      : (t.site === 'gold' ? 3 : 0) + mine * 2.3 - enemy * 0.6 + ns.length * 0.25 +
        ns.reduce((v, n) => v + siteValue(s, n) * 0.28, 0);
    const v = siteValue(s, id) * 2 + position + ((id * 7919 + s.version) % 13) / 40;
    if (v > score) {
      score = v;
      best = id;
    }
  });
  return { type: 'pick', player: p, territory: best };
}

function safest(s: GameState, p: number): number {
  const mine = territoriesOf(s, p);
  let best = mine[0];
  let score = -Infinity;
  for (const t of mine) {
    const v = -threat(s, p, t) * 2 + defense(s, t) - (s.territories[t].site ? 0.5 : 0);
    if (v > score) {
      score = v;
      best = t;
    }
  }
  return best;
}

function cheapest(s: GameState, stock: Stock, item: Item) {
  // Spend ordinary goods before gold, which is the flexible currency.
  const options = recipes(s.settings.level, item).filter((r) => canPay(stock, r.cost));
  options.sort((a, b) => a.cost.gold - b.cost.gold);
  return options[0];
}

function develop(s: GameState, p: number): Action | null {
  const items = affordable(s, p);
  const stock = s.players[p].stock;
  const mine = territoriesOf(s, p);
  if (items.includes('city')) {
    const r = cheapest(s, stock, 'city');
    let best = -1;
    let score = -Infinity;
    const yieldGain = (id: number) => s.territories[id].site === 'horses' || isDoubled(s, id) ? 0 : siteValue(s, id);
    for (const t of mine) {
      if (!canPlace(s, p, 'city', t)) continue;
      let v = yieldGain(t);
      for (const n of neighbors(s, t)) if (s.territories[n].owner === p) v += yieldGain(n);
      v -= Math.max(0, threat(s, p, t) + 2) * 0.6;
      if (s.settings.chance === 'low') {
        for (const n of neighbors(s, t)) {
          if (s.territories[n].owner === p) continue;
          const a = bearing(s, p, n), d = defense(s, n);
          const pair = a + 2 < d && a + 4 >= d && cityBundles(stock) >= 2 && neighbors(s, n).some(x => x !== t && canPlace(s, p, 'city', x));
          const gain = pair ? 1 : winOdds(s, a + 2, d) - winOdds(s, a, d);
          v += gain * (8 + siteValue(s, n) + (s.territories[n].city ? 8 : 0));
        }
      }
      if (v > score) {
        score = v;
        best = t;
      }
    }
    if (best >= 0 && r) return { type: 'build', player: p, item: 'city', territory: best, pay: r.pay };
  }
  if (items.includes('weapon')) {
    const r = cheapest(s, stock, 'weapon');
    const cities = cityCount(s, p);
    const save = stock.gold < 4 && cities < s.settings.citiesToWin &&
      (cities + 1 === s.settings.citiesToWin || (s.settings.chance === 'high' && mine.length > 3));
    if (r && !(r.pay === 'gold' && save)) {
      let best = -1;
      let score = -Infinity;
      for (const t of mine) {
        if (!canPlace(s, p, 'weapon', t)) continue;
        let v = threat(s, p, t) + (s.territories[t].city ? 3 : 0) + (s.players[p].stockpile === t ? 4 : 0);
        // Prefer borders where the bonus actually changes the odds.
        for (const n of neighbors(s, t)) {
          const o = s.territories[n].owner;
          if (o === p) continue;
          const a = bearing(s, p, n), d = defense(s, n);
          const gain = winOdds(s, a + 3, d) - winOdds(s, a, d);
          v += (gain + 0.15) * (3 + siteValue(s, n) + (s.territories[n].city ? 6 : 0));
        }
        if (v > score) {
          score = v;
          best = t;
        }
      }
      if (best >= 0) return { type: 'build', player: p, item: 'weapon', territory: best, pay: r.pay };
    }
  }
  if (items.includes('boat') && stock.timber >= 3) {
    const t = mine.find((x) => canPlace(s, p, 'boat', x));
    if (t !== undefined) return { type: 'build', player: p, item: 'boat', territory: t, pay: 'goods' };
  }
  return null;
}

function ship(s: GameState, p: number): Action | null {
  const now = s.players[p].stockpile;
  const best = safest(s, p);
  if (now < 0) return { type: 'ship', player: p, move: { kind: 'stockpile', to: best } };
  if (best !== now && threat(s, p, now) > threat(s, p, best) + 1) {
    return { type: 'ship', player: p, move: { kind: 'stockpile', to: best } };
  }
  return null;
}

function forcesFor(s: GameState, p: number, target: number): (Force | null)[] {
  const out: (Force | null)[] = [null];
  const T = s.territories;
  const own = (t: number) => T[t].owner === p;
  for (const via of neighbors(s, target)) {
    if (!own(via)) continue;
    if (s.conquest.attacksLeft > 1 && T[via].weapon && !T[target].weapon) out.push({kind: 'weapon', from: via});
    for (const from of neighbors(s, via)) {
      if (from === target || !own(from) || !T[from].horse || adjacent(s, from, target)) continue;
      out.push({ kind: 'horse', from, via, weaponFrom: T[from].weapon ? from : T[via].weapon ? via : undefined });
    }
  }
  if (s.settings.level >= 3) {
    const seas = info(s).territories[target].seas;
    s.territories.forEach((t, from) => {
      if (!own(from)) return;
      for (const sea of new Set(t.boats)) {
        if (!seas.includes(sea) || freeBerths(s, target, sea) <= 0) continue;
        // Cargo from a land bordering the target already counts; carry it only from farther away.
        const far = !adjacent(s, from, target);
        out.push({ kind: 'boat', from, sea, horse: far && t.horse, weapon: far && t.weapon });
      }
    });
  }
  return out;
}

/** Lands this lord already attacked or gave up on during this conquest phase. */
function triedThisPhase(s: GameState, p: number): Set<number> {
  const tried = new Set<number>();
  for (let i = s.log.length - 1; i >= 0; i--) {
    const e = s.log[i].event;
    if (e.kind === 'phase') break;
    if (e.kind === 'battle' && e.attacker === p) tried.add(e.target);
    if (e.kind === 'pass' && e.player === p && e.target !== undefined) tried.add(e.target);
  }
  return tried;
}

// Evaluate newly reachable moves on the board after a successful capture.
function followUp(s: GameState, p: number, target: number, force: Force | null, tried: Set<number>): number {
  const after = { ...s, conquest: {...s.conquest, attacksLeft: s.conquest.attacksLeft - 1},
    territories: s.territories.map(t => ({...t, boats: [...t.boats]})) };
  occupy(after, p, target, force);
  let best = 0;
  for (const n of neighbors(after, target)) {
    const next = after.territories[n];
    if (next.owner === p || tried.has(n)) continue;
    const previous = winOdds(s, bearing(s, p, n), defense(s, n));
    if (previous === 1) continue;
    const d = defense(after, n);
    let odds = 0;
    for (const f of forcesFor(after, p, n)) {
      odds = Math.max(odds, winOdds(after, attackStrength(after, p, n, f), d));
      if (odds === 1) break;
    }
    const owner = after.players[next.owner];
    const loot = owner?.stockpile === n ? Math.min(10, GOODS.reduce((sum,g) => sum + owner.stock[g], 0)) : 0;
    best = Math.max(best, (odds - previous) * (2 + 1.5 * siteValue(s, n) + (next.city ? 13 : 0) + loot));
  }
  const danger = threat(after, p, target);
  return best - (danger >= 0 ? 0.4 : 0) * (1 + siteValue(s, target) + (after.territories[target].city ? 6 : 0));
}

function conquer(s: GameState, p: number): Action | null {
  const T = s.territories;
  let best: Action | null = null;
  let bestScore = 0.4;
  const threshold = s.settings.chance === 'high' ? 0.2 : 0.25;
  const canFollow = s.conquest.attacksLeft > 1;
  const lead = leader(s);
  // Never ask the same neighbors about the same land twice in one turn.
  const tried = triedThisPhase(s, p);
  T.forEach((t, target) => {
    if (t.owner === p || tried.has(target)) return;
    const touching = neighbors(s, target).some((n) => T[n].owner === p);
    if (!touching && s.settings.level < 3) return;
    for (const force of forcesFor(s, p, target)) {
      if (!touching && force?.kind !== 'boat') continue;
      const pv = previewAttack(s, p, target, force);
      if (!pv.possible) continue;
      const alone = winOdds(s, pv.attack, pv.defense);
      let odds = alone;
      if (s.settings.chance === 'high') {
        odds = (2 * alone + pv.best + pv.worst) / 4;
      } else if (pv.best !== pv.worst) {
        let attack = pv.attack, def = pv.defense;
        for (const ally of pv.allies) {
          if (!s.players[ally.player].ai) continue;
          const side = allySide(s, ally.player, target, t.owner);
          if (side === 'attacker') attack += ally.strength;
          if (side === 'defender') def += ally.strength;
        }
        odds = (3 * winOdds(s, attack, def) + alone) / 4;
      }
      if (odds < threshold) continue;
      let value = 1 + siteValue(s, target) * 2.5 + (t.city ? 14 : 0) + (t.weapon ? 7 : 0) + (t.horse ? 3 : 0) + t.boats.length;
      if (t.owner >= 0 && s.players[t.owner].stockpile === target) {
        const st = s.players[t.owner].stock;
        value += GOODS.reduce((n, g) => n + st[g], 0) * 1.2 + 2;
      }
      if (t.owner === lead) value += 1.5;
      if (canFollow) value += followUp(s, p, target, force, tried);
      if (s.settings.chance === 'high') value += 5;
      if (t.owner < 0) value -= 0.5;
      const risk = !force ? 0 : force.kind === 'boat'
        ? 2 + (force.horse ? 1 : 0) + (force.weapon ? 2 : 0)
        : 1 + (force.kind === 'horse' && force.weaponFrom !== undefined ? 2 : 0);
      const score = value * odds - (1 - odds) * (risk + (canFollow ? 0.7 : 0));
      if (score > bestScore) {
        bestScore = score;
        best = { type: 'plan', player: p, target, force };
      }
    }
  });
  if (best) return best;
  // Nothing worth attacking: maybe tuck the stockpile somewhere safer.
  const now = s.players[p].stockpile;
  if (!s.conquest.usedStockpileMove && now >= 0) {
    const safe = safest(s, p);
    if (safe !== now && threat(s, p, now) > 0 && threat(s, p, safe) < threat(s, p, now) - 1) {
      return { type: 'moveStockpile', player: p, to: safe };
    }
  }
  return null;
}

/** How far a lord is ahead of everyone else (cities count most). */
function standing(s: GameState, q: number): number {
  return cityCount(s, q) * 10 + territoriesOf(s, q).length;
}

/** Is this lord clearly ahead of every other lord (not just by a land or two)? */
function runaway(s: GameState, q: number): boolean {
  if (q < 0) return false;
  const mine = standing(s, q);
  const best = Math.max(...s.players.filter((x) => x.alive && x.id !== q).map((x) => standing(s, x.id)));
  return cityCount(s, q) > 0 && mine >= best + 10 ? true : mine >= best * 1.3 + 3;
}

function allySide(s: GameState, p: number, target: number, defender: number): Side {
  const attacker = currentPlayer(s);
  // Gang up only on a lord who is clearly running away with the game.
  if (runaway(s, attacker) && defender >= 0) return 'defender';
  if (runaway(s, defender)) return 'attacker';
  if (defender < 0) return 'neutral';
  // Otherwise mostly stay out; join in only against a neighbor that
  // threatens us far more than the other side does.
  const fromAttacker = territoriesOf(s, p).reduce((n, t) => n + bearing(s, attacker, t), 0);
  const fromDefender = territoriesOf(s, p).reduce((n, t) => n + bearing(s, defender, t), 0);
  void target;
  if (fromAttacker >= fromDefender + 5) return 'defender';
  if (fromDefender >= fromAttacker + 5) return 'attacker';
  return 'neutral';
}

function cityBundles(st: Stock): number {
  const bundles = Math.min(...GOODS.map(g => st[g]));
  return bundles + Math.floor((st.gold - bundles) / 4);
}

function tradeGain(s: GameState, stock: Stock, receive: Stock, pay: Stock): number {
  if (!canPay(stock, pay)) return -1;
  const after = {...stock};
  for (const g of GOODS) after[g] += receive[g] - pay[g];
  const cities = cityBundles(after) - cityBundles(stock);
  if (cities < 0) return -1;
  const value = (st: Stock) => GOODS.reduce((n,g) => n + st[g], 0) * 3 + st.gold * 2 +
    GOODS.filter(g => st[g] > 0).length * 3 + (st.iron > 0 && st.coal > 0 ? 4 : 0) +
    (s.settings.level >= 3 && st.timber >= 3 ? 3 : 0);
  return value(after) - value(stock) + cities * 10;
}

function proposeTrade(s: GameState, p: number): Action | null {
  if (s.settings.level < 2) return null;
  const contacted = new Set<number>();
  for (let i = s.log.length - 1; i >= 0; i--) {
    const e = s.log[i].event;
    if (e.kind === 'phase') break;
    if (e.kind !== 'offer') continue;
    if (e.from === p) return null;
    if (s.players[e.from].ai) contacted.add(e.to);
  }
  const me = s.players[p].stock;
  let best: Action | null = null, score = 0;
  for (const q of s.players) {
    if (!q.alive || q.id === p || (!q.ai && (contacted.has(q.id) || s.trade.ready.includes(q.id)))) continue;
    if (s.trade.offers.some(o => o.from === q.id || o.to === q.id)) continue;
    for (const want of GOODS) {
      if (q.stock[want] < 2) continue;
      for (const give of GOODS) {
        if (give === want || me[give] < 2) continue;
        const payment = {gold: 0, iron: 0, coal: 0, timber: 0};
        const request = {...payment};
        payment[give] = 1;
        request[want] = 1;
        const mine = tradeGain(s, me, request, payment);
        const theirs = tradeGain(s, q.stock, payment, request);
        if (Math.min(mine, theirs) <= 0) continue;
        const rank = 2 * mine + theirs + (q.ai ? 0 : 12);
        if (rank > score) {
          score = rank;
          best = {type: 'offer', player: p, to: q.id, give: payment, get: request};
        }
      }
    }
  }
  return best;
}
