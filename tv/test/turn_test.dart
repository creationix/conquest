import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/session.dart';
import 'package:conquest_tv/ui/standings.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_test.dart' show gameApp, gameAt, key, loadFonts, settle, tvScreen;

GameState conquest() =>
    gameAt(Settings(level: 3, chance: 'high', selection: 'deal', seed: 'TVTEST'), 3, (s) => s.year >= 2 && s.phase == 'conquest' && currentPlayer(s) == 0);

void main() {
  setUpAll(loadFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
  });

  testWidgets('standings distinguish a tie from a winning lead', (tester) async {
    final state = conquest();
    for (final t in state.territories) {
      t.city = false;
    }
    for (final p in [0, 1]) {
      for (final id in territoriesOf(state, p).take(3)) {
        state.territories[id].city = true;
      }
    }
    Future<void> show() => tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Standings(state)));
    await show();
    expect(find.textContaining('Tied at 3'), findsOneWidget);
    state.territories[territoriesOf(state, 1).first].city = false;
    await show();
    expect(find.textContaining('Red wins this year'), findsOneWidget);
  });

  testWidgets('early pass can be cancelled with Back or confirmed explicitly', (tester) async {
    tvScreen(tester);
    final session = Session(conquest());
    addTearDown(session.close);
    final version = session.state.version;
    await tester.pumpWidget(gameApp(session));
    await settle(tester);
    expect(find.byType(Standings), findsOneWidget);
    await tester.tap(find.text('End turn'));
    await settle(tester);
    expect(find.text('Keep playing'), findsOneWidget);
    expect(find.textContaining('CITIES TO WIN'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(session.state.version, version);
    await tester.tap(find.text('End turn'));
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester, 100);
    expect(session.state.version, greaterThan(version));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
