// Plays the games in test/parity_cases.json with the TypeScript reference engine and
// writes what test/parity_test.dart checks the Dart port against:
//   node tool/parity.ts > test/parity_expected.json
import { readFileSync } from 'node:fs';
import { actors, createGame, tryApply } from '../../src/engine/rules.ts';
import { chooseAction } from '../../src/engine/ai.ts';
import type { Action, GameState, Settings, PlayerSetup } from '../../src/engine/types.ts';

const cases = JSON.parse(readFileSync(new URL('../test/parity_cases.json', import.meta.url), 'utf8')) as (Settings & { players: number; aiDepths?: (1|2|3)[]; styles?: PlayerSetup['personality'][] })[];
const out = cases.map(({ players, aiDepths, styles, ...settings }) => {
  const names = ['Red', 'Blue', 'Green', 'Yellow', 'Purple', 'Orange', 'Teal'];
  let s: GameState = createGame(settings, Array.from({ length: players }, (_, i) => ({ name: names[i], color: i, ai: true, aiDepth: aiDepths?.[i], personality: styles?.[i] })));
  // The same loop as GameHost, without the pauses.
  for (let steps = 0; s.phase !== 'over' && steps < 4000; steps++) {
    const before = s;
    for (const p of actors(s).filter((p) => p >= 0 && s.players[p].ai && s.players[p].alive)) {
      const a = chooseAction(s, p);
      if (!a) continue;
      let r = tryApply(s, a);
      if (r.error) {
        const pass: Action = s.phase === 'trade' ? { type: 'ready', player: p, ready: true } : { type: 'done', player: p };
        r = tryApply(s, pass);
        if (r.error && s.phase === 'conquest') r = tryApply(s, { type: 'cancel', player: p });
      }
      s = r.state;
      break;
    }
    if (s === before) break;
  }
  return {
    cells: s.map.cells,
    winner: s.winner,
    year: s.year,
    version: s.version,
    eventCount: s.eventCount,
    seed: s.seed,
    owners: s.territories.map((t) => t.owner),
    stocks: s.players.map((p) => p.stock),
    lastEvents: s.log.slice(-20),
  };
});
console.log(JSON.stringify(out));
