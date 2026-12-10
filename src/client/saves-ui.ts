// Saving a game under a name, and the list of saved games, as on the TV app.

import { COLORS } from '../engine/types.ts';
import { h, mount } from './dom.ts';
import { deleteGame, describeGame, games, nameGame, type SavedGame } from './saves.ts';

/** A saved game as a button: its name, the people's colors and a line about it. */
export function gameButton(g: SavedGame, onclick: () => void, primary = false, label = g.name): HTMLElement {
  return h(
    'button.two',
    { class: primary ? 'primary' : '', onclick },
    h('span', label, ...g.humans.map((c) => h('i.dot', { style: { background: COLORS[c].fill } }))),
    h('span.sub', describeGame(g)),
  );
}

export interface SavePromptOptions {
  game: SavedGame;
  title: string;
  /** The way out that doesn't save, and the question asked before it, when it throws the game away. */
  otherLabel: string;
  onOther: () => void;
  confirmOther?: string;
  backLabel: string;
  onBack: () => void;
  /** After the game is saved. */
  onSaved: () => void;
}

/** Asks whether to save a game that isn't saved yet: under the name offered, under another, or not. */
export function showSavePrompt(root: HTMLElement, o: SavePromptOptions) {
  const g = o.game;
  const save = (name: string) => {
    nameGame(g.id, name);
    o.onSaved();
  };
  const card = h('div.card');
  const page = (...children: HTMLElement[]) => mount(card, ...children);
  const ask = () =>
    page(
      h('h2', o.title),
      h('p', describeGame(g).replace(' · Not saved', '')),
      h(
        'div.stack',
        h('button.primary', { onclick: () => save(g.name) }, `Save as “${g.name}”`),
        h('button', { onclick: naming }, 'Save with another name'),
        h('button', { onclick: o.confirmOther ? confirming : o.onOther }, o.otherLabel),
        h('button.quiet', { onclick: o.onBack }, o.backLabel),
      ),
    );
  const naming = () => {
    const input = h('input', { value: g.name, maxLength: 40, 'aria-label': 'Name', style: { width: '100%' } }) as HTMLInputElement;
    input.addEventListener('keydown', (e) => e.key === 'Enter' && save(input.value));
    page(h('h2', 'Name this game'), input, h('div.stack', h('button.primary', { onclick: () => save(input.value) }, 'Save'), h('button.quiet', { onclick: ask }, 'Back')));
    setTimeout(() => input.select(), 30);
  };
  const confirming = () =>
    page(
      h('h2', o.confirmOther!),
      h('p', describeGame(g)),
      h('div.stack', h('button.primary', { onclick: ask }, 'Keep it'), h('button.danger', { onclick: o.onOther }, o.otherLabel)),
    );
  ask();
  mount(root, h('div.screen', h('div.overlay', card)));
}

/** Every saved game, most recently played first: choose one to play it. */
export function showSavedGames(root: HTMLElement, o: { onOpen: (g: SavedGame) => void; onBack: () => void }) {
  const list = h('div.stack');
  const render = () => {
    const all = games();
    if (!all.length) return o.onBack();
    mount(
      list,
      all.map((g) =>
        h(
          'div.row.saved',
          gameButton(g, () => o.onOpen(g)),
          h(
            'button.quiet.small',
            {
              'aria-label': `Delete ${g.name}`,
              onclick: () => {
                if (!confirm(`Delete “${g.name}”? It cannot be brought back.`)) return;
                deleteGame(g.id);
                render();
              },
            },
            'Delete',
          ),
        ),
      ),
    );
  };
  render();
  mount(
    root,
    h(
      'div.screen',
      h('div.scroll', h('div.sheet', { style: { maxWidth: '520px' } }, h('div.topbar', h('button.quiet', { onclick: o.onBack }, '‹ Home')), h('h1', 'Saved games'), list)),
    ),
  );
}
