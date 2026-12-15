import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/session.dart';
import 'package:conquest_tv/ui/map_view.dart' show MapView;
import 'package:conquest_tv/ui/standings.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;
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

  testWidgets('build a catapult on a phone with mixed goods', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = conquest()..phase = 'development';
    s.settings.citiesToWin = 0;
    s.players.first
      ..stock = Stock(2, 3, 3, 2)
      ..stockpile = territoriesOf(s, 0).first;
    final session = Session(s);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester);
    final at = territoriesOf(s, 0).first;
    tester.widget<MapView>(find.byType(MapView)).onPick!(at);
    await settle(tester);
    final button = find.text('Build catapult');
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    expect(session.state.territories[at].catapult, isTrue);
    expect(session.state.players.first.stock.total, 10 - catapultCost);
    expect(button, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('catapult preview, cancellation and flight with the remote', (tester) async {
    tvScreen(tester);
    final s = conquest();
    s.settings.citiesToWin = 0;
    s.territories[territoriesOf(s, 0).first].catapult = true;
    s.players.first
      ..stock = Stock(shotCost)
      ..stockpile = territoriesOf(s, 0).first;
    for (final t in s.territories) {
      t.weapon = true;
      if (t.owner != 0) t.catapult = true;
    }
    final session = Session(s);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.textContaining('Destroy catapult in'), findsOneWidget);
    expect(find.text('Destroy weapon'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(session.state.players.first.stock.total, shotCost);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(session.state.log.last.event.kind, 'shot');
    expect(session.state.log.last.event['item'], 'weapon');
    expect(session.state.territories[session.state.log.last.event.i('target')].catapult, isTrue);
    expect(session.state.conquest.attacksLeft, 2);
    expect(session.state.players.first.stock.total, 0);
    await settle(tester, 2400);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('incoming deals show what a player could build', (tester) async {
    tvScreen(tester);
    final s = gameAt(Settings(level: 2, chance: 'low', selection: 'deal'), 3, (s) => s.phase == 'trade');
    s.players[0].stock = Stock(1, 2, 1);
    s.players[1].stock = Stock(0, 0, 0, 2);
    final pending = apply(s, Action('offer', 1, to: [0], give: Stock(0, 0, 0, 1), get: Stock(0, 1)));
    final session = Session(pending);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester);
    expect(find.textContaining('After this you could build a city.', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await settle(tester);
    expect(session.state.players[0].stock.timber, 1);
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
