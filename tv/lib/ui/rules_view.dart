// How to play, scrolled with the remote's up and down.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'widgets.dart';

/// The rules, for one level (1 Beginner to 4 Expert) or, with none, for all of them.
List<(String, String)> rulesFor(int? level) {
  final all = level == null;
  final lv = level ?? 4;
  bool at(int l) => lv >= l;
  String only(int l, String name) => all ? ' ($name+)' : '';
  final steps = <String>[
    'Development (from year 2): spend your stockpile on cities${at(3) ? ', weapons and boats' : ' and weapons'}.',
    'Production: every resource site you own adds to your stockpile. A city doubles the production of its land and your neighboring lands. Pastures breed horses. In the first year, everyone places their stockpile: lose that land and the conqueror takes it all.',
    if (at(2)) 'Trading (3+ lords${all ? ', Intermediate+' : ''}): make deals out loud, then record them. Nothing is binding!',
    'Shipment: move your stockpile somewhere safer${at(4) ? (all ? ' (Expert: or move a weapon, horse or boat)' : ', or move a weapon, horse or boat') : ''}.',
    'Conquest: each lord may attack twice. The second attack may instead move the stockpile.',
  ];
  return [
    (
      '',
      'Conquest is a game of land, wealth and war for 2 to 7 lords. Be the first to own enough cities (3 by default) at the end of a year. Cities you capture count too.',
    ),
    (
      'Choosing lands',
      'Lords take turns claiming territories until the map is full (or the lands are dealt out fairly). Lands with resource sites (${at(2) ? 'gold, iron, coal, timber, horses' : 'gold and horses'}) are the most valuable; lands next to your own are easier to defend.',
    ),
    (
      'Each year',
      '${[for (var i = 0; i < steps.length; i++) '${i + 1}. ${steps[i]}'].join('\n')}\n'
          'With medium or high chance, production${at(2) ? ', trading' : ''} and shipment may be skipped some years.',
    ),
    (
      'Costs',
      'Weapon: 2 gold${at(2) ? ', or 1 iron + 1 coal${only(2, 'Intermediate')}' : ''}.\n'
          'City: 4 gold${at(2) ? ', or 1 gold + 1 iron + 1 coal + 1 timber' : ''}.\n'
          '${at(3) ? 'Boat${only(3, 'Advanced')}: 3 gold, or 3 timber.\n' : ''}'
          'Only one city, one weapon and one horse fit in a territory.',
    ),
    (
      'Battle',
      'Defense: 1 for the land itself, plus 1 for each bordering land of the same owner. Horses add 1, cities 2, weapons 3 (in the land and in its bordering lands of the same owner)${at(3) ? ', and each boat in the land adds 2' : ''}.\n\n'
          'Attack: 1 for each of your lands bordering the target, plus the horses, cities and weapons in them. You can bring one extra force: a horse from two lands away (it may pick up a weapon on the way)${at(3) ? ', or a boat (+2) that may carry a horse and a weapon across the water' : ''}.\n\n'
          'Other lords with forces next to the target choose to help the attacker, help the defender, or stay out.\n\n'
          'Chance: Low: the stronger side always wins, ties go to the attacker. Medium: ties are a coin toss. High: odds are in proportion to strength. If you lose (medium or high), anything you brought is lost and your turn ends.\n\n'
          'Win a battle and you take everything in the land: its site, city, weapon, horse${at(3) ? ', boats' : ''} and even a stockpile.',
    ),
    if (all)
      (
        'Levels',
        'Beginner: only gold and horses, and no trading. Intermediate: all five resources. Advanced: adds boats. Expert: weapons, horses and boats can also be shipped.',
      ),
    (
      'The remote',
      'Arrows move the cursor over the map; the prompt on the right follows it. OK on the map jumps to the prompt\'s main button; OK again does it. '
          'Right from the map\'s edge, or left from the prompt, moves between them. Settings change with left and right. Back steps back, and opens the menu.',
    ),
  ];
}

class RulesView extends StatefulWidget {
  final VoidCallback onClose;

  /// The game's level, to leave out what it doesn't use; null shows every level.
  final int? level;
  const RulesView({super.key, required this.onClose, this.level});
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
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
      decoration: BoxDecoration(
        color: const Color(0xff102c38),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Focus(
        autofocus: true,
        onKeyEvent: _key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.level == null ? 'How to play' : 'How to play · ${const {1: 'Beginner', 2: 'Intermediate', 3: 'Advanced', 4: 'Expert'}[widget.level]}',
              style: tTitle.copyWith(fontSize: 26),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (h, body) in rulesFor(widget.level)) ...[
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
            Text('Up and down to scroll · OK or Back to close', textAlign: TextAlign.center, style: tSmall),
          ],
        ),
      ),
    ),
  );
}
