// The game's sound, the same as the TV app's (tv/lib/ui/sound.dart): recorded
// sounds for events and music, and a loop of wind and sea under the map. The
// files in /sounds are the TV's (tv/assets/sounds, made by tv/tool/sounds.dart),
// as AAC: for f in tv/assets/sounds/*.wav; do afconvert -f m4af -d aac -b 96000 "$f" "sounds/$(basename "${f%.wav}").m4a"; done
//
// Sound is Off / Soft / Full (Soft to start), the wind and sea On / Off, and
// the music (a march for a battle won, Bach for the victory) On / Off. The
// rules for not being annoying live here: taps tick quietly and vary in pitch,
// no more than a few long sounds at once, the wind and sea dip under big
// moments and music, and everything stops in the background. Unlocked on the
// first tap, as iOS requires.

export type SoundLevel = 'off' | 'soft' | 'full';
export const SOUND_LEVELS: SoundLevel[] = ['off', 'soft', 'full'];
const MASTER: Record<SoundLevel, number> = { off: 0, soft: 0.5, full: 1 };

/** Every sound file, all loaded once sound is unlocked. */
const NAMES = [
  'ambience', 'anchors', 'attack', 'back', 'boat', 'build', 'claim', 'coal', 'conquered', 'eliminated', 'error', 'fate', 'fate2',
  'focus', 'gold', 'horses', 'iron', 'march', 'marseillaise', 'offer', 'plunder', 'prelude', 'produce', 'repelled', 'select',
  'skipped', 'stockpile', 'tick0', 'tick1', 'tick2', 'timber', 'trade', 'turn', 'victory', 'weapon', 'year',
] as const;
export type SoundName = (typeof NAMES)[number];
const SHORT = new Set<string>(['tick0', 'tick1', 'tick2', 'focus', 'select', 'back', 'error']);

function read(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function write(key: string, value: string) {
  try {
    localStorage.setItem(key, value);
  } catch {
    /* ignore */
  }
}

const settings = {
  level: (SOUND_LEVELS as string[]).includes(read('conquest-sound') ?? '') ? (read('conquest-sound') as SoundLevel) : 'soft',
  ambience: read('conquest-ambience') !== 'off',
  music: read('conquest-tunes') !== 'off',
};

export const soundLevel = () => settings.level;
export const ambienceOn = () => settings.ambience;
export const musicOn = () => settings.music;

export function setSoundLevel(l: SoundLevel) {
  settings.level = l;
  write('conquest-sound', l);
  sync();
  play('select');
}

export function setAmbience(on: boolean) {
  settings.ambience = on;
  write('conquest-ambience', on ? 'on' : 'off');
  sync();
}

export function setMusic(on: boolean) {
  settings.music = on;
  write('conquest-tunes', on ? 'on' : 'off');
  if (!on) stopMusic();
}

let ctx: AudioContext | null = null;
let master: GainNode | null = null;
const buffers = new Map<string, AudioBuffer | null>();
const playing: AudioBufferSourceNode[] = [];

function load(name: string) {
  if (!ctx || buffers.has(name)) return;
  buffers.set(name, null);
  const c = ctx;
  fetch(`/sounds/${name}.m4a`)
    .then((r) => r.arrayBuffer())
    // The callback form: Safari before 14.1 has no promise.
    .then((data) => new Promise<AudioBuffer>((ok, fail) => c.decodeAudioData(data, ok, fail)))
    .then((b) => {
      buffers.set(name, b);
      if (name === 'ambience') sync();
    })
    .catch(() => buffers.delete(name));
}

function init() {
  if (!ctx) {
    const AC = window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AC) return;
    // On iPhone, let the game's sound play even with the ring/silent switch on.
    try {
      const nav = navigator as unknown as { audioSession?: { type: string } };
      if (nav.audioSession) nav.audioSession.type = 'playback';
    } catch {
      /* optional */
    }
    ctx = new AC();
    master = ctx.createGain();
    master.connect(ctx.destination);
    // Older iOS needs a sound started inside the first gesture.
    try {
      const src = ctx.createBufferSource();
      src.buffer = ctx.createBuffer(1, 1, 22050);
      src.connect(ctx.destination);
      src.start(0);
    } catch {
      /* ignore */
    }
    for (const n of NAMES) load(n);
  }
  if (!document.hidden && ctx.state !== 'running') ctx.resume().catch(() => {});
  sync();
}

const foreground = () => typeof document !== 'undefined' && !document.hidden;

/** Plays a sound by name, `delay` ms from now. `gain` is 0..1 before the level; `duck` dips the wind and sea. */
export function play(name: SoundName, o: { gain?: number; delay?: number; duck?: boolean } = {}) {
  if (!ctx || !master || settings.level === 'off' || !foreground()) return;
  if (o.delay) {
    setTimeout(() => play(name, { ...o, delay: 0 }), o.delay);
    return;
  }
  const buffer = buffers.get(name);
  if (!buffer) return;
  const long = !SHORT.has(name);
  if (long && playing.length >= 4) {
    try {
      playing.shift()!.stop();
    } catch {
      /* already done */
    }
  }
  if (o.duck) dip();
  const src = ctx.createBufferSource();
  src.buffer = buffer;
  const g = ctx.createGain();
  g.gain.value = o.gain ?? 1;
  src.connect(g).connect(master);
  if (long) {
    playing.push(src);
    src.onended = () => playing.splice(playing.indexOf(src) >>> 0, 1);
  }
  src.start();
}

let lastTick = 0;
let tickVariant = 0;

/** A light tap (a choice made in a row of buttons): rate-limited, its pitch varied. */
export function tick() {
  const now = performance.now();
  if (now - lastTick < 55) return;
  lastTick = now;
  tickVariant = (tickVariant + 1 + Math.floor(Math.random() * 2)) % 3;
  play(`tick${tickVariant}` as SoundName, { gain: 0.8 });
}

let lastFate = 0;
let fateLow = false;

/** A computer lord makes a move on the map: da-da-da-DUM, alternating as in the symphony, never two at once. */
export function fate(force = false) {
  if (!(settings.music || force)) return;
  const now = performance.now();
  if (!force && now - lastFate < 1200) return;
  lastFate = now;
  play(fateLow ? 'fate2' : 'fate', { gain: 0.75 });
  fateLow = !fateLow;
}

// ---------------------------------------------------------------------------
// Music: one piece at a time, the wind and sea stepping back while it plays.

let song: AudioBufferSourceNode | null = null;
let songTimer: ReturnType<typeof setTimeout> | null = null;

/** Plays a piece of music, replacing any piece already playing; `force` plays it with music off (to try it). */
export function playMusic(name: SoundName, o: { gain?: number; delay?: number; force?: boolean } = {}) {
  if (!ctx || !master || settings.level === 'off' || !foreground() || !(settings.music || o.force)) return;
  if (o.delay) {
    if (songTimer) clearTimeout(songTimer);
    songTimer = setTimeout(() => playMusic(name, { ...o, delay: 0 }), o.delay);
    return;
  }
  const buffer = buffers.get(name);
  if (!buffer) return;
  stopMusic();
  const src = (song = ctx.createBufferSource());
  src.buffer = buffer;
  const g = ctx.createGain();
  g.gain.value = o.gain ?? 1;
  src.connect(g).connect(master);
  src.onended = () => {
    if (song === src) {
      song = null;
      undip();
    }
  };
  duck = 0.2;
  setLoopGain();
  src.start();
}

export function stopMusic() {
  if (songTimer) clearTimeout(songTimer);
  songTimer = null;
  const s = song;
  song = null;
  if (s) {
    try {
      s.stop();
    } catch {
      /* already done */
    }
    undip();
  }
}

/** A battle won: a few bars of a march, chosen at random. */
export function battleWon(delay = 0) {
  const pieces: SoundName[] = ['anchors', 'marseillaise', 'victory'];
  playMusic(pieces[Math.floor(Math.random() * pieces.length)], { gain: 0.85, delay });
}

// ---------------------------------------------------------------------------
// Wind and sea, under the map while a game is open.

let loopWanted = false;
let loop: AudioBufferSourceNode | null = null;
let loopGain: GainNode | null = null;
let duck = 1;
let unduck: ReturnType<typeof setInterval> | null = null;

const loopLevel = () => 0.55 * duck;

function setLoopGain(fade = 0.05) {
  if (ctx && loopGain) loopGain.gain.setTargetAtTime(loopLevel(), ctx.currentTime, fade);
}

/** Lowers the wind and sea for a big moment, then brings them back slowly. */
function dip() {
  if (song) return; // already low under the music
  duck = 0.35;
  setLoopGain();
  undip(12);
}

function undip(hold = 0) {
  if (unduck) clearInterval(unduck);
  let steps = 0;
  unduck = setInterval(() => {
    if (++steps < hold) return; // hold under the sound
    duck = Math.min(1, duck + 0.05);
    setLoopGain();
    if (duck >= 1 && unduck) clearInterval(unduck);
  }, 200);
}

/** The game screen wants the wind and sea while it is up. */
export function gameOpen(open: boolean) {
  loopWanted = open;
  if (!open) stopMusic();
  sync();
}

function sync() {
  if (!ctx || !master) return;
  master.gain.setTargetAtTime(MASTER[settings.level], ctx.currentTime, 0.03);
  const on = loopWanted && settings.ambience && settings.level !== 'off' && foreground();
  const buffer = buffers.get('ambience');
  if (on && !loop && buffer) {
    loop = ctx.createBufferSource();
    loop.buffer = buffer;
    loop.loop = true;
    loopGain = ctx.createGain();
    loopGain.gain.value = 0;
    loop.connect(loopGain).connect(master);
    loop.start();
    setLoopGain(0.7); // fade in over a couple of seconds
  } else if (!on && loop) {
    try {
      loop.stop();
    } catch {
      /* already done */
    }
    loop = null;
    loopGain = null;
  }
}

/** Start listening for the first gesture, button presses and visibility changes. */
export function setupAudio() {
  for (const ev of ['pointerdown', 'touchend', 'click', 'keydown']) window.addEventListener(ev, init, true);
  document.addEventListener('click', (e) => {
    if ((e.target as HTMLElement).closest?.('button')) play('select', { gain: 0.6 });
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) stopMusic();
    sync();
    if (ctx) (document.hidden ? ctx.suspend() : ctx.resume()).catch(() => {});
  });
}
