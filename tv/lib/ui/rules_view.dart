// A guide to choosing a level, or a field guide for the current game.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../engine/rules.dart' show catapultCost, catapultRange, shotCost;
import '../engine/types.dart';
import 'setup_screen.dart' show levelNames;
import 'widgets.dart';

List<(String, String)> rulesFor(Settings? settings, {int lords = 7, bool keys = true}) {
  final overview = settings == null;
  final level = settings?.level ?? 4;
  final goods = level >= 2;
  final boats = level >= 3;
  final trade = goods && lords >= 3;
  final chance = settings?.chance;
  final target = settings?.citiesToWin ?? 3;
  return [
    if (settings?.domination != true)
      (
        overview ? 'City race' : 'How to win',
        'End a year with at least $target cities${overview ? ' (the default goal)' : ''} and more than any rival. Captured cities count. If the leaders tie, play another year. You also win immediately as the last lord standing.',
      ),
    if (overview || settings.domination)
      (
        overview ? 'Domination' : 'How to win · Domination',
        'Take the last land of each rival. You win immediately as the last lord standing, even if some lands are unclaimed. Build as many cities as you like for income and defense.',
      ),
    if (overview || settings.domination)
      (
        'Computer styles · Domination',
        'Choose a style for each computer in New game. Balanced grows cities and saves for later shots. Builder keeps investing in cities. Rival spends sooner and favors enemy catapults. Skill controls how far each lord looks ahead.',
      ),
    if (overview || settings.domination)
      (
        'Catapults · Domination only',
        'Choose a land in Development and spend $catapultCost goods to place a catapult. Each land holds one. Fire once per lord per Conquest turn for $shotCost goods, keeping both attacks. The nearest catapult in range fires up to $catapultRange squares, even across water. Both lands can be behind the front line.',
      ),
    if (overview || settings.domination)
      (
        'Moving a catapult',
        'Use Shipment to move one land, or bring a catapult into a bordering land you attack. It adds no strength. If the attack fails, you lose it. Capture its land to take it. Horses cannot carry it.${boats ? ' A boat can carry a catapult as its only cargo.' : ''}',
      ),
    if (overview || settings.domination)
      (
        'What a shot destroys',
        'Choose one piece to destroy. The first choice is the enemy catapult, then a weapon, city, one boat or horse. The land, its resource site and stockpile stay with its owner. Follow up with an ordinary attack to take it.',
      ),
    if (!overview)
      switch (level) {
        1 => ('Your first city', 'Save 4 gold. Build beside a gold site to double its income, or on a threatened border for 2 more defense.'),
        2 => (
          'Plan your purchases',
          'Use iron and coal for a weapon so you can save gold for cities.${trade ? ' If you lack one good, try a trade before the next year.' : ''}',
        ),
        3 => ('Watch the coast', 'Check which shores share a sea. A boat can reach a rival across the water even if none of your lands touch theirs.'),
        _ => ('Plan your shipment', 'You get one move before combat. Decide whether your stockpile needs shelter or a border needs reinforcements.'),
      },
    if (overview) ...[
      ('Choose a level', 'Each level adds new choices. Set Chance separately to decide how much luck matters.'),
      ('Beginner', 'Learn to surround a land. Spend gold on cities and weapons. Pastures breed horses. There is no trading.'),
      ('Intermediate', 'Add iron, coal and timber. Use them instead of gold for some purchases. With at least three lords, you can trade goods.'),
      ('Advanced', 'Build boats to attack across water. A boat can carry a horse and a weapon. Watch your coast even when your borders are secure.'),
      ('Expert', 'Use Shipment to move a weapon, horse or boat instead of your stockpile. Reinforce a border before anyone attacks.'),
    ],
    (
      keys ? 'Using the remote' : 'Choosing a land',
      keys
          ? 'Move with the arrows. Press OK to choose the highlighted land or action. Use Left and Right to change settings. Back retraces a step or opens the menu.'
          : 'Tap a land to inspect it. Tap it again to choose it, or use the action panel. Tap water to clear your choice. Pinch to zoom and drag to explore. Pinch inward to see the whole board.',
    ),
    (
      'Your first year',
      '${settings?.selection == 'deal'
              ? 'Check the lands you were dealt.'
              : overview
              ? 'Take turns claiming lands or deal them out at setup.'
              : 'Take turns claiming lands. Any leftovers stay unclaimed.'} Look for ${goods ? 'gold, iron, coal, timber and pastures' : 'gold and pastures'}. A cluster of your lands can defend one another.\n\n'
          'Start with Production. Place your stockpile somewhere well defended. Whoever takes that land gets all your stored goods. The first lord moves to the back of the line each new year.',
    ),
    (
      'Development · from year 2',
      'Spend the goods you saved last year. Each land holds one city, one weapon and one horse at most.\n\n'
          'City · 4 gold${goods ? ' or 1 each of gold, iron, coal and timber' : ''}\n'
          'Weapon · 2 gold${goods ? ' or 1 iron and 1 coal' : ''}'
          '${boats ? '\nBoat · 3 gold or 3 timber at a free berth on your coast' : ''}',
    ),
    (
      'Production',
      'Each goods site gives you one unit. A city doubles that yield on its land and your bordering lands. Each pasture breeds one horse if there is room there or on connected land you own.',
    ),
    if (trade)
      (
        'Trading · three or more lords',
        'Offer goods and say what you want in return. Accepting swaps the goods immediately. If you send the same offer to several lords, only the first can accept. Mark yourself ready when done.',
      ),
    (
      'Shipment',
      'Move your stockpile to any other land you own, or pass.'
          '${overview || settings.domination ? ' In Domination, you can instead move a catapult to a neighboring land you own${boats ? ' or ship it alone by boat' : ''}.' : ''}'
          '${level == 4 ? '\n\n${overview ? 'At Expert, you' : 'You'} can instead move one piece between your lands. A weapon moves one step. A horse moves up to two steps through your lands and can pick up a weapon. A boat sails to a free berth on the same sea and can carry a horse and a weapon.' : ''}',
    ),
    (
      'Conquest',
      'You have two attacks. You can spend one of them to move your stockpile. Look at the odds before committing. Other lords bordering the target can support either side or sit out.\n\n'
          'Win and you take the land and everything on it. If you lose, the pieces you brought are gone and you cannot attack again this turn.',
    ),
    (
      'Counting strength',
      'Count 1 for each of your lands bordering the target. The defender counts the target too. On those lands add 1 per horse, 2 per city and 3 per weapon.${boats ? ' Boats on the target add 2 each to defense.' : ''}\n\n'
          'You may bring one force. If you win, it moves into the captured land. A horse can come from two steps away and carry a weapon.${boats ? ' A boat adds 2 and can bring a horse and a weapon across the same sea.' : ''} Nearby pieces already counted never score twice.',
    ),
    (
      'Chance',
      [
        if (overview || chance == 'low') 'Low · The stronger side wins. The attacker wins ties.',
        if (overview || chance == 'medium') 'Medium · The stronger side wins. Ties are a coin toss.',
        if (overview || chance == 'high') 'High · Your share of the total strength is your chance to win. An attack of 6 against 4 wins 60% of the time.',
        if (chance != 'low')
          '${overview ? 'On Medium and High, ' : ''}Production${trade ? ', Trading' : ''} and Shipment each have a 1 in 4 chance of being skipped. The first Production always happens.',
      ].join('\n\n'),
    ),
  ];
}

class RulesView extends StatefulWidget {
  final VoidCallback onClose;

  /// The game's level, to leave out what it doesn't use; null shows every level.
  final Settings? settings;
  final int lords;
  const RulesView({super.key, required this.onClose, this.settings, this.lords = 7});
  @override
  State<RulesView> createState() => _RulesViewState();
}

class _RulesViewState extends State<RulesView> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final a = arrowOf(e.logicalKey);
    final d = a == LogicalKeyboardKey.arrowDown ? 140.0 : (a == LogicalKeyboardKey.arrowUp ? -140.0 : 0.0);
    if (d == 0) {
      if (isActivate(e.logicalKey)) {
        widget.onClose();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final to = (_scroll.offset + d).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(to, duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xd9040e14),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Container(
      width: fitWidth(context, 640),
      padding: EdgeInsets.symmetric(horizontal: isPortrait(context) ? 16 : 28, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xff102c38),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Focus(
        autofocus: true,
        onKeyEvent: _key,
        child: ValueListenableBuilder<bool>(
          valueListenable: InputMode.keyboard,
          builder: (context, keys, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.settings == null ? 'How to play' : 'How to play · ${levelNames[widget.settings!.level]}',
                style: tTitle.copyWith(fontSize: isPortrait(context) ? 21 : 26),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (h, body) in rulesFor(widget.settings, lords: widget.lords, keys: keys)) ...[
                        if (h.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 14, bottom: 4),
                            child: Text(h, style: tTitle.copyWith(fontSize: 18, color: accent)),
                          ),
                        Text(body, style: tBody),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (keys)
                Text('Up and down to scroll · OK or Back to close', textAlign: TextAlign.center, style: tSmall)
              else
                TvButton('Close', primary: true, onPressed: widget.onClose),
            ],
          ),
        ),
      ),
    ),
  );
}
