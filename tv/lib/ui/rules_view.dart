import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../engine/rules.dart' show catapultCost, catapultRange, shotCost;
import '../engine/types.dart';
import 'guide_diagram.dart';
import 'icons.dart';
import 'setup_screen.dart' show levelNames;
import 'widgets.dart';

typedef _Section = (String, String);
typedef _Lesson = (Example, List<_Section>);

const _levels = [
  ('Beginner', 'Collect gold, raise horses and surround rival lands. Build cities and weapons.'),
  ('Intermediate', 'Add iron, coal and timber. Make deals with other lords and unlock new ways to build.'),
  ('Advanced', 'Sail between coasts. Carry a horse and a weapon across the same sea.'),
  ('Expert', 'Move a piece during Shipment. Reinforce a border or set up a longer attack.'),
];

List<_Lesson> _lessons(Settings? settings, int level, int lords, bool keys) {
  final browsing = settings == null;
  final goods = level >= 2;
  final boats = level >= 3;
  final trade = goods && lords >= 3;
  final chance = settings?.chance;
  final siege = browsing || settings.domination;
  final target = settings?.citiesToWin ?? 3;
  final currency = goods ? 'goods' : 'gold';
  return [
    (
      settings?.domination == true ? Example.capture : Example.city,
      [
        if (settings?.domination != true)
          (
            browsing ? 'City race' : 'How to win',
            'Finish a year with at least $target cities${browsing ? ' by default' : ''} and more than any rival. Captured cities count. If the leaders tie, play another year. The last lord standing wins immediately.',
          ),
        if (siege)
          (
            browsing ? 'Domination' : 'How to win · Domination',
            'Take the last land of every rival. You win immediately, even if some lands are unclaimed. Cities still improve income and defense.',
          ),
        (
          'The order of a year',
          'Develop your lands, collect production, ${trade ? 'trade, ' : ''}make one shipment and attack. Skip Development in year one. The first lord goes last next year.',
        ),
        if (browsing)
          (
            'Computer opponents',
            'Casual looks one move ahead. Strategic anticipates replies. Expert also uses a trained model to compare future boards. Choose each lord’s skill separately.',
          ),
      ],
    ),
    (
      Example.store,
      [
        (
          'Your first year',
          '${browsing
              ? 'Claim lands in turns or have them dealt.'
              : settings.selection == 'deal'
              ? 'Check the lands you were dealt.'
              : 'Take turns claiming lands. Leftovers stay unclaimed.'} Look for ${goods ? 'gold, iron, coal, timber and pastures' : 'gold and pastures'}. Neighboring lands help defend each other.',
        ),
        (
          'Protect your stockpile',
          'After Production, choose a secure land for your goods. Whoever takes it gets everything stored there. Move it inland before the border falls.',
        ),
        keys
            ? (
                'Using the remote',
                'Move with the arrows. Press OK to choose a land or action. Left and Right change settings. Back retraces a step or opens the menu.',
              )
            : (
                'Choosing a land',
                'Tap a land to inspect it. Tap again to choose it or use the action panel. Tap water to clear your choice. Pinch to zoom and drag to explore.',
              ),
      ],
    ),
    (
      Example.city,
      [
        (
          'Development',
          'From year two, choose what to build, then choose a lit land and confirm payment. '
              '${keys ? '' : 'You can also select a land first to see what fits. '}Each land holds at most one city, one weapon and one horse.',
        ),
        (
          'Building costs',
          'City · 4 gold${goods ? ' or 1 each of gold, iron, coal and timber' : ''}\nWeapon · 2 gold${goods ? ' or 1 iron and 1 coal' : ''}${boats ? '\nBoat · 3 gold or 3 timber at a free coastal berth' : ''}${siege ? '\nCatapult · $catapultCost $currency in Domination' : ''}',
        ),
        ('Where to build', 'A city beside several of your sites can improve them all. A border city also adds 2 strength to nearby battles.'),
      ],
    ),
    (
      Example.harvest,
      [
        (
          'Production',
          'Each goods site produces one unit. A city doubles the yield on its own land and on bordering lands you own. Two nearby cities still give just double.',
        ),
        ('Pastures', 'A pasture breeds one horse if there is room there or on connected land you own. Horses stay on the map, outside the stockpile.'),
      ],
    ),
    if (trade)
      (
        Example.swap,
        [
          (
            'Trading',
            'With at least three lords still playing, offer goods and name what you want. For example, if you have coal but lack iron, offer spare timber for iron. Next year you can build a weapon.',
          ),
          (
            'Accept or decline',
            'An accepted deal swaps the goods immediately. If several lords receive the same offer, only the first can accept. Mark yourself ready when finished.',
          ),
        ],
      ),
    (
      level == 4 ? Example.ride : Example.store,
      [
        (
          'Shipment',
          'Move your stockpile to any other land you own, or pass.${siege ? ' In Domination, you can instead move a catapult one land${boats ? ' or ship it alone by boat' : ''}.' : ''}',
        ),
        if (level == 4)
          (
            'Reinforce a border',
            'Instead of the stockpile, move one piece between your lands. A weapon moves one step. A horse moves up to two steps through your lands and can pick up a weapon. A boat sails to a free berth on the same sea and can carry a horse and a weapon.',
          ),
      ],
    ),
    (
      Example.capture,
      [
        (
          'Conquest',
          'You have two attacks. Choose a target, check the odds and decide what to bring. You may spend one attack moving your stockpile.${lords >= 3 ? ' Other lords bordering the target can add their neighboring strength to either side or sit out.' : ''}',
        ),
        (
          'Win or retreat',
          'Win and you take the land and everything on it. Lose and the pieces you brought are gone. You cannot attack again this turn.${siege ? ' An unused catapult shot is still available after your attacks.' : ''}',
        ),
      ],
    ),
    (
      Example.ride,
      [
        (
          'Counting strength',
          'Count 1 for each of your lands bordering the target. The defender counts the target too. On those lands add 1 per horse, 2 per city and 3 per weapon.${boats ? ' Boats on the target add 2 each to defense.' : ''}',
        ),
        (
          'Bring one force',
          'A horse can come from two steps away through your land and carry a weapon. For example, two bordering lands and a horse give 3 strength. Nearby pieces already counted never score twice. If you win, the force moves onto the captured land.',
        ),
      ],
    ),
    if (boats)
      (
        Example.sail,
        [
          (
            'Across the water',
            'Build a boat on your coast. Choose a rival shore on the same sea, even if you have no land beside it. A boat adds 2 strength to the attack.',
          ),
          (
            'Cargo',
            'Bring a horse, a weapon or both from the departure land.${siege ? ' In Domination, a catapult takes the entire boat.' : ''} Check the odds before committing the crew.',
          ),
        ],
      ),
    (
      Example.capture,
      [
        (
          'Chance',
          [
            if (browsing || chance == 'low') 'Low · The stronger side wins. The attacker wins ties.',
            if (browsing || chance == 'medium') 'Medium · The stronger side wins. Ties are a coin toss.',
            if (browsing || chance == 'high') 'High · Your share of total strength is your chance to win. An attack of 6 against 4 wins 60% of the time.',
          ].join('\n\n'),
        ),
        if (chance != 'low')
          (
            'Skipped phases',
            '${browsing ? 'On Medium and High, ' : ''}Production${trade ? ', Trading' : ''} and Shipment each have a 1 in 4 chance of being skipped. The first Production always happens.',
          ),
      ],
    ),
    if (siege) ...[
      (
        Example.siege,
        [
          (
            'Catapults · Domination',
            'During Development, spend $catapultCost $currency to place a catapult. Each land holds one. Once per lord per Conquest turn, spend $shotCost $currency to fire without using an attack.',
          ),
          (
            'Choose a piece',
            'The nearest catapult fires up to $catapultRange squares between map icons, even over water or behind the front line. Choose one piece to destroy. The default order is catapult, weapon, city, one boat, horse. The land, site and stockpile stay with their owner.',
          ),
        ],
      ),
      (
        Example.haul,
        [
          (
            'Moving a catapult',
            'Move it one land during Shipment or bring it into a bordering land you attack. It adds no strength. If the attack fails, you lose it. Capture its land to take it. Horses cannot carry it.${boats ? ' A boat can carry it alone.' : ''}',
          ),
          (
            'Computer styles · Domination',
            'Balanced grows cities before saving for shots. Builder keeps investing in cities. Rival spends sooner and favors enemy catapults. Choose each style independently of skill in New game.',
          ),
        ],
      ),
    ],
  ];
}

List<(String, String)> rulesFor(Settings? settings, {int lords = 7, bool keys = true}) =>
    settings == null ? _levels : [for (final lesson in _lessons(settings, settings.level, lords, keys)) ...lesson.$2];

class RulesView extends StatefulWidget {
  final VoidCallback onClose;
  final Settings? settings;
  final int lords;
  const RulesView({super.key, required this.onClose, this.settings, this.lords = 7});
  @override
  State<RulesView> createState() => _RulesViewState();
}

class _RulesViewState extends State<RulesView> {
  final _scroll = ScrollController();
  final _rows = List.generate(4, (_) => GlobalKey());
  late int _level = widget.settings?.level ?? 0;
  final _currentTopic = GlobalKey();
  int? _topic;
  int _choice = 0, _page = 0;
  bool get _overview => _level == 0;
  void _show(int level, [int page = 0]) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _topic = null;
      _level = level;
      _page = page;
      if (level > 0) _choice = level - 1;
    });
    if (level == 0) _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _rows[_choice].currentContext;
    if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 160));
  });
  void _browse(int index) {
    setState(() => _topic = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _currentTopic.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: .5);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(KeyEvent e, int count) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = arrowOf(e.logicalKey);
    final dx = k == LogicalKeyboardKey.arrowRight
        ? 1
        : k == LogicalKeyboardKey.arrowLeft
        ? -1
        : 0;
    final dy = k == LogicalKeyboardKey.arrowDown
        ? 1
        : k == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    if (isActivate(k)) {
      if (e is KeyDownEvent) {
        if (_overview) {
          _show(_choice + 1);
        } else if (_topic == null) {
          _browse(_page);
        } else if (_topic == -1) {
          _show(0);
        } else {
          _show(_level, _topic!);
        }
      }
    } else if (dx == 0 && dy == 0) {
      return KeyEventResult.ignored;
    } else if (_overview) {
      setState(() => _choice = (_choice + dx + dy) % 4);
      _reveal();
    } else if (_topic != null) {
      final extra = widget.settings == null ? 1 : 0;
      _browse((_topic! + dx + dy + extra) % (count + extra) - extra);
    } else if (dx != 0) {
      _show(_level, (_page + dx) % count);
    } else if (_scroll.hasClients) {
      _scroll.animateTo(
        (_scroll.offset + dy * 120).clamp(0.0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    }
    return KeyEventResult.handled;
  }

  Widget _action(String text, VoidCallback fn, {bool highlight = false}) => Semantics(
    button: true,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: fn,
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: highlight ? accent : chip, borderRadius: BorderRadius.circular(12)),
          child: Text(
            text,
            style: tBody.copyWith(color: highlight ? bg : textColor, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ),
  );

  Widget _contents(List<_Lesson> lessons) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Topics', style: tTitle),
        for (int i = widget.settings == null ? -1 : 0; i < lessons.length; i++)
          Padding(
            key: _topic == i ? _currentTopic : null,
            padding: const EdgeInsets.only(top: 6),
            child: _action(i < 0 ? 'All levels' : '${i + 1}  ·  ${lessons[i].$2.first.$1}', () => i < 0 ? _show(0) : _show(_level, i), highlight: i == _topic),
          ),
      ],
    ),
  );

  Widget _options(bool keys) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Choose a level', style: tTitle.copyWith(color: accent)),
      const SizedBox(height: 4),
      const Text('Each level includes the rules above it. Pick one to read its guide.', style: tMuted),
      for (var i = 0; i < _levels.length; i++)
        Padding(
          key: _rows[i],
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            button: true,
            selected: keys && _choice == i,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _choice = i),
              child: GestureDetector(
                onTap: () => _show(i + 1),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _choice == i ? chipHi : chip,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _choice == i && keys ? accent : line, width: 2),
                  ),
                  child: Row(
                    children: [
                      GameIcon(const ['city', 'trade', 'boat', 'horse'][i], size: 26, color: accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_levels[i].$1, style: tTitle.copyWith(fontSize: 17)),
                            const SizedBox(height: 3),
                            Text(_levels[i].$2, style: tBody.copyWith(fontSize: 14)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text('›', style: tTitle),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: ColoredBox(
      color: bg,
      child: ValueListenableBuilder<bool>(
        valueListenable: InputMode.keyboard,
        builder: (context, keys, _) {
          final lessons = _lessons(widget.settings, _level, widget.lords, keys);
          final index = _page.clamp(0, lessons.length - 1);
          final (example, sections) = lessons[index];
          return Focus(
            autofocus: true,
            onKeyEvent: (_, e) => _key(e, lessons.length),
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 660 && box.maxWidth > box.maxHeight;
                final pad = wide ? 22.0 : 14.0;
                final diagram = GuideDiagram(example: _overview ? const [Example.city, Example.swap, Example.sail, Example.ride][_choice] : example);
                final body = RawScrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  thumbColor: accent,
                  radius: const Radius.circular(4),
                  thickness: 3,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(right: 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!wide) ...[diagram, const SizedBox(height: 14)],
                        if (_overview)
                          _options(keys)
                        else
                          for (final (title, body) in sections) ...[
                            Text(
                              title,
                              style: tTitle.copyWith(color: accent, fontSize: title == sections.first.$1 ? 23 : 18),
                            ),
                            const SizedBox(height: 6),
                            Text(body, style: tBody.copyWith(height: 1.42, fontSize: 16)),
                            const SizedBox(height: 16),
                          ],
                      ],
                    ),
                  ),
                );
                void prev() => _show(_level, (index - 1) % lessons.length);
                void next() => _show(_level, (index + 1) % lessons.length);
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: wide ? 12 : 8),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          if (wide) ...[const GameIcon('city', size: 26, color: accent), const SizedBox(width: 12)],
                          Expanded(
                            child: Text(_overview ? 'How to play' : 'How to play · ${levelNames[_level]}', style: tTitle.copyWith(fontSize: wide ? 23 : 17)),
                          ),
                          if (!_overview && widget.settings == null) ...[_action('Levels', () => _show(0)), const SizedBox(width: 6)],
                          _action('Close', widget.onClose),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: _topic != null
                            ? _contents(lessons)
                            : wide
                            ? Row(
                                children: [
                                  Expanded(flex: 9, child: diagram),
                                  SizedBox(width: pad + 4),
                                  Expanded(flex: 11, child: body),
                                ],
                              )
                            : body,
                      ),
                      const SizedBox(height: 8),
                      if (_topic != null)
                        _action('Return to page', () => _show(_level, index))
                      else if (_overview && keys)
                        const Text('Arrows to choose   ·   OK to open   ·   Back to close', style: tMuted)
                      else if (!_overview)
                        Row(
                          children: [
                            _action('‹  Prev', prev),
                            Expanded(
                              child: Semantics(
                                button: true,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _browse(index),
                                    child: Column(
                                      children: [
                                        Text('Topics   ${index + 1} / ${lessons.length}', style: tBody.copyWith(color: accentHi)),
                                        const SizedBox(height: 5),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            for (int i = 0; i < lessons.length; i++)
                                              Container(
                                                width: i == index ? 16 : 5,
                                                height: 5,
                                                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                                decoration: BoxDecoration(color: i == index ? accent : chipHi, borderRadius: BorderRadius.circular(4)),
                                              ),
                                          ],
                                        ),
                                        if (keys && wide)
                                          Text(
                                            'Left / right for pages   ·   Up / down to scroll   ·   OK for topics   ·   Back to close',
                                            style: tSmall,
                                            textAlign: TextAlign.center,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            _action('Next  ›', next, highlight: true),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
  );
}
