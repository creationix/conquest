// The privacy policy, inside the game: both stores ask for that, and it opens
// no browser. assets/privacy.md is a copy of the site's privacy.md, which a
// test keeps the same. And the question that a tester is asked once.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'widgets.dart';

/// Over whatever is on the screen, which gets its focus back afterwards.
Future<void> openPrivacy(BuildContext context) => Navigator.of(context).push<void>(
  PageRouteBuilder(opaque: false, transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, _, _) => const PrivacyView()),
);

/// The policy's paragraphs and list items, each on one line, without its title.
List<String> privacyParagraphs(String markdown) => markdown
    .split(RegExp(r'\n\n|\n(?=- )'))
    .map((each) => each.replaceAll(RegExp(r'\s+'), ' ').trim().replaceFirst(RegExp('^- '), ''))
    .where((each) => each.isNotEmpty && !each.startsWith('# '))
    .toList();

class PrivacyView extends StatefulWidget {
  const PrivacyView({super.key});
  @override
  State<PrivacyView> createState() => _PrivacyViewState();
}

class _PrivacyViewState extends State<PrivacyView> {
  final _policy = rootBundle.loadString('assets/privacy.md');

  /// `**bold**` is all the policy uses.
  static Widget _paragraph(String text) => Text.rich(
    TextSpan(
      children: [
        for (final (i, part) in text.split('**').indexed) TextSpan(text: part, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
      ],
    ),
    style: tBody,
  );

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).maybePop();
    return CallbackShortcuts(
      bindings: {
        for (final key in const [LogicalKeyboardKey.escape, LogicalKeyboardKey.backspace, LogicalKeyboardKey.gameButtonB]) SingleActivator(key): close,
      },
      child: Shortcuts(
        shortcuts: wasdShortcuts,
        child: FutureBuilder(
          future: _policy,
          builder: (context, policy) => overlayCard(width: fitWidth(context, 640), [
            const Text('Privacy', style: tTitle),
            const SizedBox(height: 8),
            // Each takes the focus, so a remote can move down the page.
            for (final (i, each) in privacyParagraphs(policy.data ?? '').indexed)
              Focus(
                key: ValueKey('privacy-$i'),
                autofocus: i == 0,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: _paragraph(each)),
              ),
            const SizedBox(height: 12),
            TvButton('Close', primary: true, onPressed: close),
          ]),
        ),
      ),
    );
  }
}

/// Asks a tester whether to share finished games, with neither answer favoured.
List<Widget> askToShare(BuildContext context, void Function(bool yes) onAnswer) => [
  Text('Share finished games?', style: tTitle.copyWith(fontSize: 24)),
  const SizedBox(height: 10),
  const Text("You're testing Lords of Llewsac. Sharing helps Tim, who makes it, balance the rules and teach the computer lords.", style: tBody),
  const SizedBox(height: 8),
  const Text(sharingSends, style: tMuted),
  const SizedBox(height: 8),
  const Text('You can change this under Sharing, on the New game screen or in a game’s menu.', style: tMuted),
  const SizedBox(height: 18),
  Row(
    children: [
      Expanded(child: TvButton('No thanks', autofocus: true, onPressed: () => onAnswer(false))),
      const SizedBox(width: 10),
      Expanded(child: TvButton('Share', onPressed: () => onAnswer(true))),
    ],
  ),
  const SizedBox(height: 10),
  TvButton('Privacy', onPressed: () => openPrivacy(context)),
];
