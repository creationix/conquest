// How to play: for one level (in a game, leaving out what it doesn't use) or
// for all of them. The same text as the TV app's (tv/lib/ui/rules_view.dart).

import { closeDialog, h, openDialog } from './dom.ts';

/** The rules as sections of paragraphs, for `level` (1 Beginner to 4 Expert) or all levels. */
export function rulesFor(level?: number): [string, string[]][] {
  const all = level === undefined;
  const at = (l: number) => (level ?? 4) >= l;
  const only = (name: string) => (all ? ` (${name}+)` : '');
  const steps = [
    `Development (from year 2): spend your stockpile on cities${at(3) ? ', weapons and boats' : ' and weapons'}.`,
    'Production: every resource site you own adds to your stockpile. A city doubles the production of its land and your neighboring lands. Pastures breed horses. In the first year, everyone places their stockpile: lose that land and the conqueror takes it all.',
    at(2) ? `Trading (3+ lords${all ? ', Intermediate+' : ''}): make deals out loud, then record them. Nothing is binding!` : '',
    `Shipment: move your stockpile somewhere safer${at(4) ? (all ? ' (Expert: or move a weapon, horse or boat)' : ', or move a weapon, horse or boat') : ''}.`,
    'Conquest: each lord may attack twice. The second attack may instead move the stockpile.',
  ].filter(Boolean);
  return [
    ['', ['Lords of Llewsac is a game of land, wealth and war for 2 to 7 lords. Be the first to own enough cities (3 by default) at the end of a year. Cities you capture count too.']],
    [
      'Choosing lands',
      [
        `Lords take turns claiming lands until the map is full (or the lands are dealt out fairly). Lands with resource sites (${at(2) ? 'gold, iron, coal, timber, horses' : 'gold and horses'}) are the most valuable; lands next to your own are easier to defend.`,
      ],
    ],
    ['Each year', [...steps.map((t, i) => `${i + 1}. ${t}`), `With medium or high chance, production${at(2) ? ', trading' : ''} and shipment may be skipped some years.`]],
    [
      'Costs',
      [
        `Weapon: 2 gold${at(2) ? `, or 1 iron + 1 coal${only('Intermediate')}` : ''}.`,
        `City: 4 gold${at(2) ? ', or 1 gold + 1 iron + 1 coal + 1 timber' : ''}.`,
        at(3) ? `Boat${only('Advanced')}: 3 gold, or 3 timber.` : '',
        'Only one city, one weapon and one horse fit in a land.',
      ].filter(Boolean),
    ],
    [
      'Battle',
      [
        `Defense: 1 for the land itself, plus 1 for each bordering land of the same owner. Horses add 1, cities 2, weapons 3 (in the land and in its bordering lands of the same owner)${at(3) ? ', and each boat in the land adds 2' : ''}.`,
        `Attack: 1 for each of your lands bordering the target, plus the horses, cities and weapons in them. You can bring one extra force: a horse from two lands away (it may pick up a weapon on the way)${at(3) ? ', or a boat (+2) that may carry a horse and a weapon across the water' : ''}.`,
        'Other lords with forces next to the target choose to help the attacker, help the defender, or stay out.',
        'Chance: Low: the stronger side always wins, ties go to the attacker. Medium: ties are a coin toss. High: odds are in proportion to strength. If you lose (medium or high), anything you brought is lost and your turn ends.',
        `Win a battle and you take everything in the land: its site, city, weapon, horse${at(3) ? ', boats' : ''} and even a stockpile.`,
      ],
    ],
    ...(all
      ? ([
          [
            'Levels',
            ['Beginner: only gold and horses, and no trading. Intermediate: all five resources. Advanced: adds boats. Expert: weapons, horses and boats can also be shipped.'],
          ],
        ] as [string, string[]][])
      : []),
    [
      'Playing together',
      [
        'Pass one device around, or play on several: one device puts the game online from its menu and shows a code, and the others join with it from their own phones, tablets, laptops or the TV app. Each device plays the lords it chose and watches the rest.',
      ],
    ],
  ];
}

/** How to play, for the game's level (in a game) or for every level. */
export function showRules(level?: number) {
  const dlg = h('dialog.rules') as HTMLDialogElement;
  const close = () => closeDialog(dlg);
  const names = ['', 'Beginner', 'Intermediate', 'Advanced', 'Expert'];
  dlg.append(
    h('div.row', h('h2', { style: { margin: '0' } }, level ? `How to play · ${names[level]}` : 'How to play'), h('span.spacer')),
    ...rulesFor(level).map(([title, paras]) => h('section', title ? h('h3', title) : null, paras.map((p) => h('p', p)))),
    h('div.row', { style: { marginTop: '16px' } }, h('span.spacer'), h('button.primary', { onclick: close }, 'Got it')),
  );
  dlg.addEventListener('close', () => dlg.remove());
  openDialog(dlg);
}
