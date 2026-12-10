// Saving a game under a name, and the list of saved games.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'store.dart';
import 'widgets.dart';

/// "2 people · Year 4 · Played yesterday", and whether it's saved.
String describeGame(SavedGame g) {
  final people = g.humans.length == 1 ? '1 person' : '${g.humans.length} people';
  return '$people · Year ${g.year} · Played ${playedWhen(g.played)}${g.named ? '' : ' · Not saved'}';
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

/// Asks whether to save a game that isn't saved yet: under the name offered,
/// under another, or not; [other] is the way out that doesn't save.
class SavePrompt extends StatefulWidget {
  final SavedGame game;
  final String title;
  final void Function(String name) onSave;
  final String otherLabel;
  final VoidCallback onOther;

  /// Asked before [onOther], when it throws the game away.
  final String? confirmOther;
  final String backLabel;
  final VoidCallback onBack;
  const SavePrompt({
    super.key,
    required this.game,
    required this.title,
    required this.onSave,
    required this.otherLabel,
    required this.onOther,
    this.confirmOther,
    required this.backLabel,
    required this.onBack,
  });
  @override
  State<SavePrompt> createState() => SavePromptState();
}

class SavePromptState extends State<SavePrompt> {
  var _editing = false, _confirming = false;
  late final _name = TextEditingController(text: widget.game.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// The remote's Back: out of naming or confirming first; false when there
  /// is nothing to step back from here.
  bool back() {
    if (!_editing && !_confirming) return false;
    setState(() => _editing = _confirming = false);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    if (_editing) {
      return _page([
        const Text('Name this game', style: tTitle),
        const SizedBox(height: 14),
        NameField(controller: _name, onSubmitted: widget.onSave),
        const SizedBox(height: 8),
        const Text('Press OK on the keyboard when it is done.', style: tSmall),
        _gap,
        TvButton('Save', primary: true, onPressed: () => widget.onSave(_name.text)),
        _gap,
        TvButton('Back', onPressed: back),
      ]);
    }
    if (_confirming) {
      return _page([
        Text(widget.confirmOther!, style: tTitle),
        const SizedBox(height: 6),
        Text(describeGame(g), style: tMuted),
        const SizedBox(height: 18),
        TvButton('Keep it', primary: true, autofocus: true, onPressed: back),
        _gap,
        TvButton(widget.otherLabel, onPressed: widget.onOther),
      ]);
    }
    return _page([
      Text(widget.title, style: tTitle),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final c in humanDots(g)) ...[Dot(c), const SizedBox(width: 6)],
          Expanded(child: Text(describeGame(g).replaceAll(' · Not saved', ''), style: tMuted)),
        ],
      ),
      const SizedBox(height: 18),
      TvButton('Save as "${g.name}"', primary: true, autofocus: true, onPressed: () => widget.onSave(g.name)),
      _gap,
      TvButton('Save with another name', onPressed: () => setState(() => _editing = true)),
      _gap,
      TvButton(widget.otherLabel, onPressed: widget.confirmOther == null ? widget.onOther : () => setState(() => _confirming = true)),
      _gap,
      TvButton(widget.backLabel, onPressed: widget.onBack),
    ]);
  }
}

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

/// Every saved game, most recently played first: choose one to play it.
class SavedGamesScreen extends StatefulWidget {
  final void Function(SavedGame) onOpen;
  final VoidCallback onBack;
  const SavedGamesScreen({super.key, required this.onOpen, required this.onBack});
  @override
  State<SavedGamesScreen> createState() => SavedGamesScreenState();
}

class SavedGamesScreenState extends State<SavedGamesScreen> {
  SavedGame? _deleting;

  bool back() {
    if (_deleting == null) return false;
    setState(() => _deleting = null);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final games = Store.games();
    if (_deleting case final g?) {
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
            setState(() => _deleting = null);
            if (Store.games().isEmpty) widget.onBack();
          },
        ),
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
                    TvButton('Delete', expand: false, onPressed: () => setState(() => _deleting = g)),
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
