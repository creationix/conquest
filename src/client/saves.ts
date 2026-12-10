// Saved games, as on the TV app (tv/lib/ui/store.dart): every game saves
// itself after each move, under a made-up name. A game the players haven't
// named is "not saved": there is at most one, and starting another game asks
// what to do with it first.

import { territoryNames } from '../engine/names.ts';
import { hashSeed } from '../engine/rng.ts';
import type { GameState } from '../engine/types.ts';

export interface SavedGame {
  id: string;
  name: string;
  named: boolean;
  /** When it was last played, in ms since 1970. */
  played: number;
  year: number;
  /** The colors of the lords played by people. */
  humans: number[];
}

const LIST = 'conquest-games';
const GAME = 'conquest-game:';

function get<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}

function set(key: string, value: unknown) {
  try {
    if (value === null) localStorage.removeItem(key);
    else localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* storage may be unavailable or full */
  }
}

/** Saved games, most recently played first. */
export function games(): SavedGame[] {
  return (get<SavedGame[]>(LIST) ?? []).sort((a, b) => b.played - a.played);
}

/** The game nobody has named yet, if there is one. */
export const unsaved = () => games().find((g) => !g.named) ?? null;

export function loadGame(id: string): GameState | null {
  const s = get<GameState>(GAME + id);
  return s && s.v === 1 && s.phase !== 'over' ? s : null;
}

/** Keeps a new game, not saved yet, in place of any earlier unsaved one. */
export function newGame(s: GameState): string {
  const id = Date.now().toString(36);
  for (const g of games()) if (!g.named) deleteGame(g.id);
  saveGame(id, s);
  return id;
}

/** Saves a game's latest state; a finished game is let go. */
export function saveGame(id: string, s: GameState) {
  if (s.phase === 'over') return deleteGame(id);
  const all = games();
  const old = all.find((g) => g.id === id);
  const taken = new Set(all.filter((g) => g.id !== id).map((g) => g.name));
  const g: SavedGame = {
    id,
    name: old?.named ? old.name : autoName(s, taken),
    named: old?.named ?? false,
    played: Date.now(),
    year: s.year,
    humans: s.players.filter((p) => !p.ai).map((p) => p.color),
  };
  set(GAME + id, s);
  set(LIST, [g, ...all.filter((x) => x.id !== id)]);
}

/** Names a game, which makes it saved. */
export function nameGame(id: string, name: string) {
  set(
    LIST,
    games().map((g) => (g.id === id ? { ...g, name: name.trim() || g.name, named: true } : g)),
  );
}

export function deleteGame(id: string) {
  set(GAME + id, null);
  set(LIST, games().filter((g) => g.id !== id));
}

// The single game saved before there was a list becomes the unsaved game.
{
  const old = get<GameState>('conquest-save-v2');
  if (old) {
    if (old.v === 1 && old.phase !== 'over') newGame(old);
    set('conquest-save-v2', null);
  }
}

const TEMPLATES = [
  'The Siege of {}',
  'Battle for {}',
  'The {} Campaign',
  'The Fall of {}',
  'Storm over {}',
  'The Road to {}',
  'Winter at {}',
  'The {} Gambit',
  'The Crown of {}',
  'The {} Uprising',
  'Banners over {}',
  'The Last Stand at {}',
];

/** A name from one of the game's lands, preferring cities of the lords played
 * by people, then their lands, then any; not one of the `taken` names. */
export function autoName(s: GameState, taken: Set<string>): string {
  const h = hashSeed(s.settings.seed);
  const names = territoryNames(h, s.territories.length);
  const human = new Set(s.players.filter((p) => !p.ai).map((p) => p.id));
  const all = s.territories.map((_, i) => i);
  let lands = all.filter((i) => s.territories[i].city && human.has(s.territories[i].owner));
  if (!lands.length) lands = all.filter((i) => human.has(s.territories[i].owner));
  if (!lands.length) lands = all;
  const base = TEMPLATES[h % TEMPLATES.length].replace('{}', names[lands[Math.floor(h / TEMPLATES.length) % lands.length]]);
  let name = base;
  for (let n = 2; taken.has(name); n++) name = `${base} ${['II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'][n - 2] ?? n}`;
  return name;
}

/** "2 people · Year 4 · Played yesterday", and whether it's saved. */
export function describeGame(g: SavedGame): string {
  const people = g.humans.length === 1 ? '1 person' : `${g.humans.length} people`;
  return `${people} · Year ${g.year} · Played ${playedWhen(g.played)}${g.named ? '' : ' · Not saved'}`;
}

export function playedWhen(ms: number, now = new Date()): string {
  const at = new Date(ms);
  const day = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((day(now) - day(at)) / 86400000);
  if (days <= 0) return 'today';
  if (days === 1) return 'yesterday';
  if (days < 7) return 'on ' + ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'][at.getDay()];
  const month = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][at.getMonth()];
  return `on ${month} ${at.getDate()}${at.getFullYear() === now.getFullYear() ? '' : ', ' + at.getFullYear()}`;
}
