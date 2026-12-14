import 'dart:convert';

import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/rules_view.dart';
import 'package:conquest_tv/ui/standings.dart';
import 'package:conquest_tv/ui/setup_screen.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';

// Blue has one land next to Red. One other land is still neutral.
GameState endgame() {
  final s = createGame(Settings(citiesToWin: 0, chance: 'low'), [PlayerSetup('Red', 0, false), PlayerSetup('Blue', 1, false)])
    ..order = [0, 1]
    ..phase = 'conquest'
    ..conquest = ConquestState(2, false, null);
  for (final t in s.territories) {
    t.owner = 0;
  }
  s.territories.first.owner = 1;
  final border = neighbors(s, 0).first;
  s.territories[border].city = true;
  s.territories[border == 1 ? 2 : 1].owner = -1;
  return s;
}

void main() {
  testWidgets('a remote can switch between a city race and Domination', (tester) async {
    final lobby = Lobby.fresh();
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff000000),
        home: SetupScreen(lobby: lobby, onStart: (_) {}, onBack: () {}),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(settings: settings, pageBuilder: (context, _, _) => builder(context)),
      ),
    );
    final goal = find.text('Victory');
    await tester.ensureVisible(goal);
    Focus.of(tester.element(goal)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(lobby.settings.domination, isTrue);
    expect(find.text('Domination'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(lobby.settings.citiesToWin, 3);
  });

  test('a city lead does not end the year in victory and more cities can be built', () {
    var s = endgame()..turn = 1;
    final lands = territoriesOf(s, 0);
    for (final t in s.territories) {
      t.city = false;
    }
    for (final t in lands.take(7)) {
      s.territories[t].city = true;
    }
    final saved = GameState.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    expect(saved.settings.domination, isTrue);
    s = apply(saved, Action('done', 1));
    expect(s.year, 2);
    expect(s.phase, 'development');
    s = apply(s, Action('done', 1));
    s.players[0]
      ..stock = Stock(4)
      ..stockpile = lands.first;
    s = apply(s, Action('build', 0, territory: lands[7], item: 'city', pay: 'gold'));
    expect(cityCount(s, 0), 8);
    saved.settings.citiesToWin = 6;
    expect(apply(saved, Action('done', 1)).winner, 0);
  });

  test('the last rival falls immediately even with unclaimed land', () {
    final plan = apply(endgame(), Action('plan', 0, target: 0));
    final s = apply(plan, Action('attack', 0));
    expect(s.phase, 'over');
    expect(s.winner, 0);
    expect(s.territories.any((t) => t.owner < 0), isTrue);
    expect(s.log.last.event.s('reason'), 'last lord standing');
    expect(apply(endgame(), Action('resign', 1)).winner, 0);
  });

  testWidgets('Domination ranks lands and explains neutral territory', (tester) async {
    final s = endgame();
    final guide = rulesFor(s.settings).first;
    expect(guide.$1, contains('Domination'));
    expect(guide.$2, contains('unclaimed'));
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Standings(s)));
    expect(find.textContaining('2 LORDS LEFT'), findsOneWidget);
    expect(find.text('1 land'), findsOneWidget);
    expect(find.textContaining('CITIES TO WIN'), findsNothing);
  });
}
