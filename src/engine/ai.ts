// Reference policy for tv/lib/engine/ai.dart.
// It reads the same state everyone sees and returns one action at a time.

import { readFileSync } from 'node:fs';
import {
  actors,
  affordable,
  bearing,
  canPay,
  catapultCost, catapultTargets, shotOptions, shotCost, stockSize, targetsFrom,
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

export function chooseAction(s: GameState, p: number): Action | null {
  const action = tacticalAction(s, p);
  return action && s.players[p].aiDepth === 3 && s.settings.chance !== 'high'
    ? refine(s, p, action) : action;
}

function tacticalAction(s: GameState, p: number): Action | null {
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
      if (s.conquest.attacksLeft <= 0) return siege(s, p) ?? { type: 'done', player: p };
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

const fleetModes = {ship: 0, timber: 1, gold: 2, reserve: 3};

function fleet(s: GameState, p: number, mode: keyof typeof fleetModes): Action | null {
  encodeBoard(s, p, true);
  const w = words;
  w[14] = fleetModes[mode];
  core.fleet();
  if (w[16] < 0) return null;
  if (mode === 'ship') return {type: 'ship', player: p, move: {
    kind: 'boat', from: w[18], to: w[16], sea: w[22], horse: !!w[21], weapon: !!w[20],
  }};
  return {type: 'build', player: p, item: 'boat', territory: w[16], sea: w[22], pay: mode === 'gold' ? 'gold' : 'goods'};
}

function develop(s: GameState, p: number): Action | null {
  const stock = s.players[p].stock;
  const mine = territoriesOf(s, p);
  if (s.settings.level >= 3 && s.settings.chance !== 'high' && (stock.timber >= 3 || stock.gold >= 3) &&
      (s.settings.citiesToWin === 0 || cityCount(s, p) + 1 < s.settings.citiesToWin)) {
    const boat = fleet(s, p, stock.timber >= 3 ? 'timber' : 'gold');
    if (boat) return boat;
  }
  if (s.settings.citiesToWin === 0) {
    const built = mine.some(t => s.territories[t].catapult);
    const style = s.players[p].personality;
    const savingYear = style === 'builder' ? 14 : style === 'rival' ? 8 : 10;
    if (!built && stockSize(stock) >= catapultCost && (s.year >= savingYear || stockSize(stock) >= catapultCost + 4)) {
      const scores = coverage(s, p);
      const territory = mine.reduce((a, b) => scores[a] >= scores[b] ? a : b);
      return {type: 'buildCatapult', player: p, territory};
    }
    if (!built && s.year >= savingYear) return null;
    if (built && style !== 'builder' && s.year >= savingYear + 4 && stockSize(stock) < shotCost + 4) return null;
  }
  const items = affordable(s, p);
  if (items.includes('city')) {
    const r = cheapest(s, stock, 'city');
    let best = -1;
    let score = -Infinity;
    const yieldGain = (id: number) => s.territories[id].site === 'horses' || isDoubled(s, id) ? 0 : siteValue(s, id);
    for (const t of mine) {
      if (!canPlace(s, p, 'city', t)) continue;
      let v = yieldGain(t);
      for (const n of neighbors(s, t)) if (s.territories[n].owner === p) v += yieldGain(n);
      const danger = threat(s, p, t);
      v -= Math.max(0, danger + 2) * 0.6;
      // Expert prefers a defensible city over a short-lived production gain.
      if (s.players[p].aiDepth !== 1) v -= Math.max(-6, danger) + (danger >= 0 ? 7 : 0);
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
        if (s.players[p].aiDepth !== 1) {
          const d = defense(s, t);
          const a = d + threat(s, p, t);
          v += (winOdds(s, a, d) - winOdds(s, a, d + 3)) * (s.territories[t].city ? 24 : 10);
        }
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
    return fleet(s, p, 'reserve');
  }
  return null;
}

function coverage(s: GameState, p: number) {
  const scores = s.territories.map(() => 0);
  for (const from of territoriesOf(s, p)) {
    for (const id of targetsFrom(s, p, from)) {
      scores[from] += neighbors(s, id).some(n => s.territories[n].owner === p) ? 3 : 1;
    }
  }
  return scores;
}

function relocate(s: GameState, p: number): Action | null {
  const pieces = territoriesOf(s, p).filter(id => s.territories[id].catapult);
  if (!pieces.length) return null;
  const scores = coverage(s, p);
  let gain = 0, best: Action | null = null;
  for (const from of pieces) {
    function consider(to: number, sea?: number) {
      if (s.territories[to].owner !== p || s.territories[to].catapult || scores[to] - scores[from] <= gain) return;
      if (sea !== undefined && freeBerths(s, to, sea) <= 0) return;
      gain = scores[to] - scores[from];
      best = { type: 'ship', player: p, move: sea === undefined ? {kind: 'catapult', from, to} :
        {kind: 'boat', from, to, sea, catapult: true, horse: false, weapon: false} };
    }
    for (const to of neighbors(s, from)) consider(to);
    for (const sea of s.territories[from].boats) {
      for (const to of info(s).seas[sea].coast) consider(to, sea);
    }
  }
  return best;
}

function ship(s: GameState, p: number): Action | null {
  const now = s.players[p].stockpile;
  const best = safest(s, p);
  if (now < 0) return { type: 'ship', player: p, move: { kind: 'stockpile', to: best } };
  if (best !== now && threat(s, p, now) > threat(s, p, best) + 1) {
    return { type: 'ship', player: p, move: { kind: 'stockpile', to: best } };
  }
  if (s.settings.citiesToWin === 0) {
    const move = relocate(s, p);
    if (move) return move;
  }
  if (s.settings.level < 4 || !s.territories.some(t => t.owner === p && t.boats.length)) return null;
  return fleet(s, p, 'ship');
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

// This retired engine is now the Node reference for the Flutter tests.
// Run the same Encantis planner as the app so skill changes have one source.
const core = new WebAssembly.Instance(new WebAssembly.Module(
  readFileSync(new URL('../../tv/web/core.wasm', import.meta.url)),
)).exports as { memory: WebAssembly.Memory; buffer(): number; fleet(): void; plan(): void; assess(): void; value_plan(): void };
const words = new Int32Array(core.memory.buffer, core.buffer(), 16384);

function siege(s: GameState, p: number): Action | null {
  let best = -1, bestScore = -1;
  let item: ReturnType<typeof shotOptions>[number] | undefined;
  for (const id of catapultTargets(s, p).keys()) {
    const t = s.territories[id];
    for (const hit of shotOptions(t)) {
      const loss = hit === 'catapult' ? 0 : hit === 'weapon' ? 3 : hit === 'horse' ? 1 : 2;
      let score = hit === 'catapult' ? 8 : 0;
      for (const n of hit === 'boat' ? [id] : [id, ...neighbors(s, id)]) {
        if (s.territories[n].owner !== t.owner) continue;
        const a = bearing(s, p, n);
        if (!a) continue;
        const d = defense(s, n);
        const gain = winOdds(s, a, d - loss) - winOdds(s, a, d);
        score += loss + Math.round(gain * 100);
      }
      if (s.players[p].personality === 'rival' && hit === 'catapult') score += 150;
      if (score > bestScore) {
        best = id;
        bestScore = score;
        item = hit;
      }
    }
  }
  if (best >= 0) return {type: 'fireCatapult', player: p, target: best, item};
  return null;
}

function encodeBoard(s: GameState, p: number, naval: boolean) {
  const map = info(s);
  const w = words;
  const depth = s.players[p].aiDepth ?? 2;
  w[0] = s.territories.length;
  w[1] = s.players.length;
  if (w[0] > 128 || w[1] > 7) throw new RangeError('Unsupported board');
  w[9] = ['low', 'medium', 'high'].indexOf(s.settings.chance);
  w[10] = p;
  w[11] = Number(s.conquest.attacksLeft > 1);
  w[13] = s.settings.level;
  w[23] = depth === 1 ? 1 : 3;
  w[31] = map.seas.length;
  for (const q of s.players) w[2 + q.id] = !q.alive ? 0 : q.ai ? 2 : 1;
  const tried = naval ? null : triedThisPhase(s, p);
  let cursor = 32 + 12 * w[0];
  for (const land of map.territories) {
    const id = land.id, t = s.territories[id];
    const owner = s.players[t.owner];
    const loot = owner?.stockpile === id ? GOODS.reduce((sum, g) => sum + owner.stock[g], 0) : -1;
    const start = cursor;
    w.set(land.neighbors, cursor);
    cursor += land.neighbors.length;
    const seas = new Set([...t.boats, ...land.seas]);
    w.set([t.owner, Math.round(siteValue(s, id) * 10), start, land.neighbors.length,
      +t.horse, +t.weapon, +t.city, t.boats.length, loot, +(tried?.has(id) ?? !!t.catapult), cursor, seas.size], 32 + id * 12);
    for (const sea of seas) {
      w.set([sea, freeBerths(s, id, sea), t.boats.filter(b => b === sea).length], cursor);
      cursor += 3;
    }
  }
}

function conquer(s: GameState, p: number): Action | null {
  encodeBoard(s, p, false);
  const w = words;
  const high = s.settings.chance === 'high';
  if (s.players[p].aiDepth === 3 && (!high || s.year <= 8)) {
    prepare(s);
    w.set([high ? 10 : 32, 1, 1], 16256);
    core.value_plan();
  } else core.plan();
  const risky = s.settings.chance === 'high' && s.conquest.attacksLeft === 2 && w[16] >= 0 &&
    winOdds(s, bearing(s, p, w[16]), defense(s, w[16])) < 0.55;
  if (w[16] < 0 || risky || (s.settings.citiesToWin === 0 && s.players[p].personality === 'rival')) {
    const shot = siege(s, p);
    if (shot) return shot;
  }
  if (w[16] >= 0) {
    const from = w[18];
    let force: Force | null = null;
    if (w[17] === 1) force = { kind: 'weapon', from };
    if (w[17] === 2) force = { kind: 'horse', from, via: w[19], weaponFrom: w[20] < 0 ? undefined : w[20] };
    if (w[17] === 3) force = { kind: 'boat', from, sea: w[22], horse: !!w[21], weapon: w[20] >= 0 };
    return { type: 'plan', player: p, target: w[16], force };
  }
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

// Reference for board_policy.dart. The tournament JSON stores features in ABI order.
const models = JSON.parse(readFileSync(new URL('../../tv/tool/board_weights.json', import.meta.url), 'utf8')) as Record<string, Record<string, number>>;
const row = (t: number) => 32 + 12 * t;
function prepare(s: GameState) {
  const sites = ['gold', 'iron', 'coal', 'timber', 'horses'];
  s.territories.forEach((t, i) => {
    words[16000 + i] = sites.indexOf(t.site ?? '') + 1 + (t.catapult ? 8 : 0);
  });
  words.set(Object.values(models[s.settings.citiesToWin === 0 ? 'domination' : 'cities']).map(v => Math.round(v * 100000)), 16240);
}

function assess() {
  core.assess();
  return words[16];
}

function position(s: GameState, p: number) {
  encodeBoard(s, p, false);
  prepare(s);
  return assess();
}

function change(i: number, delta: number) {
  words[i] += delta;
  const score = assess();
  words[i] -= delta;
  return score;
}

function unlock(s: GameState, p: number, give: Stock, get: Stock) {
  const stock = s.players[p].stock, after = {...stock};
  for (const g of GOODS) after[g] += get[g] - give[g];
  let best = 0;
  for (const item of ['city', 'weapon', 'boat'] as const) {
    const costs = recipes(s.settings.level, item);
    if (costs.some(r => canPay(stock, r.cost)) || !costs.some(r => canPay(after, r.cost))) continue;
    const base = position(s, p);
    const offset = item === 'city' ? 6 : item === 'weapon' ? 5 : 7;
    for (const t of territoriesOf(s, p)) {
      if (canPlace(s, p, item, t)) best = Math.max(best, change(row(t) + offset, 1) - base);
    }
  }
  return best;
}

function decline(s: GameState, p: number, q: number, give: Stock, get: Stock) {
  if (!s.players[q].ai) return false;
  const ours = position(s, p);
  words[10] = q;
  return assess() >= ours && unlock(s, q, get, give) > unlock(s, p, give, get) + 15000;
}

function refine(s: GameState, p: number, a: Action): Action {
  let best = a, high = -Infinity;
  if (a.type === 'build' && a.item !== 'boat') {
    position(s, p);
    for (const t of territoriesOf(s, p)) {
      if (!canPlace(s, p, a.item, t)) continue;
      const score = change(row(t) + (a.item === 'city' ? 6 : 5), 1) + (a.territory === t ? 10000 : 0);
      if (score > high) {
        high = score;
        best = {...a, territory: t};
      }
    }
  } else if (a.type === 'done' && s.phase === 'shipment' && s.settings.level >= 4) {
    high = position(s, p) + 7000;
    for (const from of territoriesOf(s, p)) {
      for (const to of neighbors(s, from)) {
        if (s.territories[to].owner !== p) continue;
        for (const field of [4, 5]) {
          const src = row(from) + field, dst = row(to) + field;
          if (!words[src] || words[dst]) continue;
          words[src] = 0;
          const score = change(dst, 1);
          words[src] = 1;
          if (score > high) {
            high = score;
            best = {type: 'ship', player: p, move: {kind: field === 4 ? 'horse' : 'weapon', from, to}};
          }
        }
      }
    }
  } else if (a.type === 'fireCatapult') {
    position(s, p);
    for (const target of catapultTargets(s, p).keys()) {
      for (const item of shotOptions(s.territories[target])) {
        const i = item === 'catapult' ? 16000 + target : row(target) + {horse: 4, weapon: 5, city: 6, boat: 7}[item];
        const score = change(i, item === 'catapult' ? -8 : -1) + (target === a.target && item === a.item ? 14000 : 0);
        if (score > high) {
          high = score;
          best = {type: 'fireCatapult', player: p, target, item};
        }
      }
    }
  } else if (a.type === 'offer') {
    const to = Array.isArray(a.to) ? a.to : [a.to];
    if (to.length === 1 && decline(s, p, to[0], a.give, a.get)) return {type: 'ready', player: p, ready: true};
  } else if (a.type === 'respond' && a.accept) {
    const o = s.trade.offers.find(o => o.id === a.offer)!;
    if (decline(s, p, o.from, o.get, o.give)) return {...a, accept: false};
  }
  return best;
}
