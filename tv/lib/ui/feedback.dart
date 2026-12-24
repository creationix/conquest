// Feedback to Tim: answers to pick and a rating from 1 to 5, sent to revision's
// inbox for the game (https://revision.studio/usage/telemetry.md), and his
// answers. Never words to type, as children play this game and could type who
// they are: testers write theirs at https://testers.revision.site/.
// The card is driven like the rest of the game: remote, keys, gamepad, touch.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:flutter/widgets.dart';

import '../engine/types.dart';
import '../platform/platform.dart';
import 'icons.dart';
import 'privacy.dart';
import 'setup_screen.dart' show settingsRows;
import 'sound.dart';
import 'store.dart';
import 'widgets.dart';

const feedbackThanks = 'Thanks: Tim will see it.';

/// What became of a note: its id once sent, or why it wasn't.
typedef FeedbackSent = ({String? id, String? error});

/// Sends a note, with a rating from 1 to 5 if there is one, and the id of
/// the game it's about if that game is shared (see play.dart). Never throws.
Future<FeedbackSent> sendFeedback(String text, {int? rating, String? play}) async {
  final note = {'text': text, 'rating': ?rating, 'play': ?play, 'channel': Store.channel};
  final said = await postJson(revisionOrigin.resolve('/_revision/feedback'), note);
  if (said == null) return (id: null, error: "Couldn't reach the server. Try again in a moment.");
  final (status, body) = said;
  final json = body is Map ? body : const {};
  if (status >= 200 && status < 300) return (id: '${json['id'] ?? ''}', error: null);
  return (id: null, error: json['error'] is String ? json['error'] as String : 'The server answered $status.');
}

/// One of Tim's answers: what the player sent, and what he says.
typedef FeedbackReply = ({String id, String asked, String text});

/// Tim's answers that this player hasn't seen. Only the web page reads them:
/// revision keeps none for a native app's notes.
Future<List<FeedbackReply>> feedbackReplies() async {
  if (!kIsWeb) return const [];
  final body = await fetchText(revisionOrigin.resolve('/_revision/feedback/replies'));
  if (body == null) return const [];
  try {
    final replies = (jsonDecode(body) as Map)['replies'] as List;
    return [
      for (final r in replies.cast<Map>())
        if (r['id'] is String && r['text'] is String) (id: r['id'] as String, asked: r['asked'] is String ? r['asked'] as String : '', text: r['text'] as String),
    ];
  } on Object {
    return const [];
  }
}

/// Says these answers were shown, so they aren't again.
Future<void> feedbackHeard(List<String> ids) async {
  if (ids.isNotEmpty) await postJson(revisionOrigin.resolve('/_revision/feedback/replies'), {'heard': ids});
}

/// The game a note is about, in one line, for what the server can't know:
/// "Game K3X9 · Level Intermediate · ... · Year 4 · In progress". No names
/// but the lords' colors.
String gameDetails(GameState s, {bool online = false}) {
  final people = s.players.where((p) => !p.ai).length;
  final win = s.log.reversed.where((e) => e.event.kind == 'win').firstOrNull?.event;
  final winner = s.winner >= 0 && s.winner < s.players.length ? s.players[s.winner] : null;
  return [
    'Game ${s.settings.seed}',
    for (final (label, value) in settingsRows(s.settings)) '$label $value',
    '${s.players.length} lords, ${people == 1 ? '1 person' : '$people people'}${online ? ', online' : ''}',
    if (s.phase == 'select') 'Choosing lands' else 'Year ${s.year}',
    if (s.phase != 'over')
      'In progress'
    else if (winner != null)
      'Won by ${winner.name} (${winner.ai ? 'computer' : 'person'})${win == null ? '' : ', ${win.s('reason')}'}'
    else
      'Game over',
    ?appDetails,
  ].join(' · ');
}

/// In the apps, which app and build: the server knows only the page's.
String? get appDetails => kIsWeb ? null : '${defaultTargetPlatform.name} app ${releaseLabel.replaceAll(' · ', ', ')}';

/// The answers there are to pick.
const feedbackAnswers = ['Too hard', 'Too easy', 'Confusing', 'Something broke'];

/// The text a note is sent with: the answers they picked (or their rating, as
/// the text can't be empty), then the details on a line of their own.
String feedbackText(Iterable<String> picked, int? rating, String? details) {
  final said = picked.isNotEmpty ? picked.join(', ') : (rating != null ? 'Rated $rating of 5' : '');
  return details == null ? said : '$said\n$details';
}

/// Five buttons, 1 to 5 stars, steered left and right with the remote.
class RatingRow extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;

  /// Focus starts on the chosen rating, or the first.
  final bool autofocus;
  const RatingRow({super.key, required this.value, required this.onChanged, this.autofocus = false});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 1; i <= 5; i++) ...[
        if (i > 1) const SizedBox(width: 8),
        Expanded(
          child: _Star(i, lit: value != null && i <= value!, chosen: value == i, autofocus: autofocus && i == (value ?? 1), onPressed: () => onChanged(i)),
        ),
      ],
    ],
  );
}

/// One rating: a star (gold up to the chosen one) and its number.
class _Star extends StatelessWidget {
  final int rating;
  final bool lit, chosen, autofocus;
  final VoidCallback onPressed;
  const _Star(this.rating, {required this.lit, required this.chosen, required this.autofocus, required this.onPressed});

  void _press() {
    Sound.play('select', gain: 0.8);
    onPressed();
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: autofocus,
    onFocusChange: (f) {
      if (f) Sound.focus();
    },
    onKeyEvent: (node, e) {
      if (e is KeyDownEvent && isActivate(e.logicalKey)) {
        _press();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: GestureDetector(
      onTap: _press,
      child: Builder(
        builder: (context) => FocusFrame(
          focused: Focus.of(context).hasPrimaryFocus,
          selected: chosen,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GameIcon('star', size: 18, color: lit ? accent : muted),
              const SizedBox(width: 4),
              Text('$rating'),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The card's contents: a rating, answers to pick, what else is sent, Send and Cancel.
/// [onDone] is called once it's sent (with the rating) or cancelled (null).
class FeedbackForm extends StatefulWidget {
  final int? rating;

  /// The game it's about, sent on its own line after the note; shown here,
  /// so the player sees all that is sent.
  final String? details;

  /// The id of the game it's about, if that game is shared.
  final String? play;
  final void Function(int? rating, bool sent) onDone;
  const FeedbackForm({super.key, this.rating, this.details, this.play, required this.onDone});

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<FeedbackForm> {
  late int? _rating = widget.rating;
  final _picked = <String>{};
  final _send = FocusNode(debugLabel: 'send feedback');
  final _done = FocusNode(debugLabel: 'feedback sent');
  bool _sending = false, _sent = false;
  String? _error;
  Timer? _close;

  @override
  void dispose() {
    _close?.cancel();
    _send.dispose();
    _done.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending || _sent) return;
    if (_picked.isEmpty && _rating == null) return setState(() => _error = 'Choose a rating or an answer.');
    setState(() {
      _sending = true;
      _error = null;
    });
    final sent = await sendFeedback(feedbackText(feedbackAnswers.where(_picked.contains), _rating, widget.details), rating: _rating, play: widget.play);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = sent.error;
      _sent = sent.error == null;
    });
    if (_sent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _done.requestFocus();
      });
      _close = Timer(const Duration(milliseconds: 2500), () => widget.onDone(_rating, true));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Feedback', style: tTitle.copyWith(fontSize: 24)),
          const SizedBox(height: 12),
          const Text(feedbackThanks, style: tBody),
          const SizedBox(height: 18),
          TvButton('OK', primary: true, autofocus: true, focusNode: _done, onPressed: () => widget.onDone(_rating, true)),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Feedback', style: tTitle.copyWith(fontSize: 24)),
        const SizedBox(height: 4),
        const Text('Tell Tim, who made the game, what you think.', style: tMuted),
        const SizedBox(height: 14),
        Text('YOUR RATING', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 6),
        RatingRow(value: _rating, autofocus: true, onChanged: (r) => setState(() => _rating = _rating == r ? null : r)),
        const SizedBox(height: 14),
        Text('ANYTHING WRONG?', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 6),
        for (var i = 0; i < feedbackAnswers.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (final (at, answer) in feedbackAnswers.sublist(i, i + 2).indexed) ...[
                if (at > 0) const SizedBox(width: 10),
                Expanded(
                  child: TvButton(
                    answer,
                    selected: _picked.contains(answer),
                    onPressed: () => setState(() => _picked.contains(answer) ? _picked.remove(answer) : _picked.add(answer)),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 8),
        Text([if (widget.details case final d?) 'Sent with it: $d', 'Grown-ups can write to tim@creationix.com.'].join('\n'), style: tSmall),
        if (_error case final e?) ...[
          const SizedBox(height: 10),
          Text(e, style: tMuted.copyWith(color: danger)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TvButton(_sending ? 'Sending…' : 'Send', primary: true, focusNode: _send, onPressed: _submit),
            ),
            const SizedBox(width: 10),
            Expanded(child: TvButton('Cancel', onPressed: () => widget.onDone(null, false))),
          ],
        ),
        const SizedBox(height: 10),
        TvButton('Privacy', onPressed: () => openPrivacy(context)),
      ],
    );
  }
}

/// Tim's answers, shown once on the title screen.
List<Widget> repliesCard(List<FeedbackReply> replies, VoidCallback onClose) => [
  Text(replies.length == 1 ? 'Tim answered your feedback' : 'Tim answered your feedback (${replies.length})', style: tTitle.copyWith(fontSize: 24)),
  for (final r in replies) ...[
    const SizedBox(height: 14),
    if (r.asked.isNotEmpty) Text('You sent: ${_firstLine(r.asked)}', style: tSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
    const SizedBox(height: 4),
    Text(r.text, style: tBody),
  ],
  const SizedBox(height: 18),
  TvButton('OK', primary: true, autofocus: true, onPressed: onClose),
];

/// The answers they picked (one line), without the game's details under it.
String _firstLine(String asked) => asked.split('\n').first;
