// The list of saved games, where they are continued, renamed and deleted.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'setup_screen.dart' show levelNames;
import 'store.dart';
import 'widgets.dart';

/// "Intermediate · Domination · 2 people · Year 4 · Played yesterday".
String describeGame(SavedGame g) {
  final people = g.humans.length == 1 ? '1 person' : '${g.humans.length} people';
  final mode = [
    ?levelNames[g.level],
    if (g.citiesToWin case final c?) c == 0 ? 'Domination' : '$c cities',
  ];
  return [...mode, people, 'Year ${g.year}', 'Played ${playedWhen(g.played)}'].join(' · ');
}

String playedWhen(int ms, {DateTime? now}) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return 'on ${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][at.weekday - 1]}';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return 'on ${months[at.month - 1]} ${at.day}${at.year == today.year ? '' : ', ${at.year}'}';
}

List<Color> humanDots(SavedGame g) => [for (final c in g.humans) lordFill(c)];

Widget _page(List<Widget> children, {double width = 460}) => Builder(
  builder: (context) => Center(
    child: SizedBox(
      width: fitWidth(context, width),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  ),
);

const _gap = SizedBox(height: 12);

/// A one-line text field that takes typing, even though the app's own keys
/// (WASD to move, Backspace for Back) would otherwise catch some of it.
class NameField extends StatefulWidget {
  final TextEditingController controller;
  final void Function(String) onSubmitted;
  final bool autofocus;
  const NameField({super.key, required this.controller, required this.onSubmitted, this.autofocus = true});
  @override
  State<NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<NameField> {
  final _focus = FocusNode(debugLabel: 'name');

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) widget.controller.selection = TextSelection(baseOffset: 0, extentOffset: widget.controller.text.length);
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.keyW): DoNothingAndStopPropagationTextIntent(),
      SingleActivator(LogicalKeyboardKey.keyA): DoNothingAndStopPropagationTextIntent(),
      SingleActivator(LogicalKeyboardKey.keyS): DoNothingAndStopPropagationTextIntent(),
      SingleActivator(LogicalKeyboardKey.keyD): DoNothingAndStopPropagationTextIntent(),
      SingleActivator(LogicalKeyboardKey.space): DoNothingAndStopPropagationTextIntent(),
      SingleActivator(LogicalKeyboardKey.backspace): DeleteCharacterIntent(forward: false),
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xff0b2430),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _focus.hasFocus ? accent : const Color(0x33ffffff), width: 2),
      ),
      child: EditableText(
        controller: widget.controller,
        focusNode: _focus,
        autofocus: widget.autofocus,
        style: DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: textColor)),
        cursorColor: accent,
        backgroundCursorColor: muted,
        selectionColor: const Color(0x66f5bd69),
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLines: 1,
        onSubmitted: widget.onSubmitted,
      ),
    ),
  );
}

/// Every saved game, most recently played first: choose one to play it, or
/// edit it to rename or delete it.
class SavedGamesScreen extends StatefulWidget {
  final void Function(SavedGame) onOpen;
  final VoidCallback onBack;
  const SavedGamesScreen({super.key, required this.onOpen, required this.onBack});
  @override
  State<SavedGamesScreen> createState() => SavedGamesScreenState();
}

class SavedGamesScreenState extends State<SavedGamesScreen> {
  /// The game being edited, and whether its name is being typed or its
  /// deletion confirmed.
  String? _editing;
  var _typing = false, _deleting = false;

  /// The last made-up name offered, so each press offers the next.
  var _variant = 0;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// The remote's Back: one step out; false on the list itself.
  bool back() {
    if (_editing == null) return false;
    setState(() {
      if (_typing || _deleting) {
        _typing = _deleting = false;
      } else {
        _editing = null;
      }
    });
    return true;
  }

  void _rename(String name) {
    Store.renameGame(_editing!, name);
    setState(() => _typing = false);
  }

  Widget _heading(SavedGame g) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(g.name, style: tTitle),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final c in humanDots(g)) ...[Dot(c), const SizedBox(width: 6)],
          Expanded(child: Text(describeGame(g), style: tMuted)),
        ],
      ),
      const SizedBox(height: 18),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final games = Store.games();
    final g = games.where((g) => g.id == _editing).firstOrNull;
    if (g != null && _typing) {
      return _page([
        const Text('Name this game', style: tTitle),
        const SizedBox(height: 14),
        NameField(controller: _name, onSubmitted: _rename),
        const SizedBox(height: 8),
        const Text('Press OK on the keyboard when it is done.', style: tSmall),
        _gap,
        TvButton('Save', primary: true, onPressed: () => _rename(_name.text)),
        _gap,
        TvButton('Back', onPressed: back),
      ]);
    }
    if (g != null && _deleting) {
      return _page([
        Text('Delete "${g.name}"?', style: tTitle),
        const SizedBox(height: 6),
        Text(describeGame(g), style: tMuted),
        const SizedBox(height: 18),
        TvButton('Keep it', primary: true, autofocus: true, onPressed: back),
        _gap,
        TvButton(
          'Delete it',
          onPressed: () {
            Store.deleteGame(g.id);
            setState(() {
              _editing = null;
              _deleting = false;
            });
            if (Store.games().isEmpty) widget.onBack();
          },
        ),
      ]);
    }
    if (g != null) {
      return _page([
        _heading(g),
        TvButton(
          'Suggest another name',
          primary: true,
          autofocus: true,
          onPressed: () {
            final (name, v) = Store.suggestName(g.id, g.name, _variant);
            Store.renameGame(g.id, name);
            setState(() => _variant = v);
          },
        ),
        _gap,
        TvButton(
          'Type a name',
          onPressed: () => setState(() {
            _name.text = g.name;
            _typing = true;
          }),
        ),
        _gap,
        TvButton('Delete this game', onPressed: () => setState(() => _deleting = true)),
        _gap,
        TvButton('Done', onPressed: back),
      ]);
    }
    return _page(width: 620, [
      const Text('Saved games', style: tTitle),
      const SizedBox(height: 14),
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, g) in games.indexed) ...[
                Row(
                  children: [
                    Expanded(
                      child: TvButton(g.name, sub: describeGame(g), dots: humanDots(g), primary: i == 0, autofocus: i == 0, onPressed: () => widget.onOpen(g)),
                    ),
                    const SizedBox(width: 10),
                    TvButton(
                      'Edit',
                      expand: false,
                      onPressed: () => setState(() {
                        _editing = g.id;
                        _variant = 0;
                      }),
                    ),
                  ],
                ),
                _gap,
              ],
            ],
          ),
        ),
      ),
      TvButton('Back', onPressed: widget.onBack),
    ]);
  }
}
