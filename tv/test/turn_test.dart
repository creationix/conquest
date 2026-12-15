import 'dart:math' show min;

import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/session.dart';
import 'package:conquest_tv/ui/map_view.dart' show MapView;
import 'package:conquest_tv/ui/standings.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/gestures.dart';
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

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('$kind can start with an item or a land, then choose payment', (tester) async {
      final touch = kind == PointerDeviceKind.touch;
      InputMode.keyboard.value = false;
      InputMode.touch.value = touch;
      tester.view.physicalSize = touch ? const Size(360, 640) : const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.reset();
        InputMode.keyboard.value = true;
        InputMode.touch.value = false;
      });
      final s = conquest()..phase = 'development';
      final mine = territoriesOf(s, 0);
      final at = mine.first;
      s.territories[at]
        ..city = false
        ..weapon = false;
      s.territories[mine.last].city = true;
      s.players.first
        ..stock = Stock(4, 1, 1, 1)
        ..stockpile = at;
      final session = Session(s);
      addTearDown(session.close);
      await tester.pumpWidget(gameApp(session));
      await settle(tester);

      Future<void> press(String label) async {
        final button = find.widgetWithText(TvButton, label);
        await tester.ensureVisible(button);
        await settle(tester);
        await tester.tap(button, kind: kind);
        await settle(tester);
      }

      Future<void> point(int t) async {
        final board = tester.getRect(find.byType(MapView));
        final k = min(board.width / s.map.width, board.height / s.map.height);
        final cell = info(s).territories[t].anchor;
        final x = cell % s.map.width, y = cell ~/ s.map.width;
        final center = board.center + Offset(x + .5 - s.map.width / 2, y + .5 - s.map.height / 2) * k;
        await tester.tapAt(center, kind: kind);
        await settle(tester);
      }

      await press('City');
      final map = tester.widget<MapView>(find.byType(MapView));
      expect(map.highlight.selectable, isNot(contains(mine.last)));
      await point(mine.last);
      expect(find.text('Place a city'), findsOneWidget);
      await point(at);
      expect(find.text('Build a city'), findsOneWidget);
      expect(find.text('Pay with gold'), findsOneWidget);
      expect(find.text('Weapon'), findsNothing);
      await press('Choose another land');
      await press('Change item');
      expect(session.state.version, s.version);
      await point(at);
      expect(find.textContaining('Build in '), findsOneWidget);
      expect(find.widgetWithText(TvButton, 'Build weapon'), findsWidgets);
      await press('Back to choices');
      await press('City');
      await point(at);
      await press('Pay with goods');
      expect(session.state.territories[at].city, isTrue);
      expect(session.state.players.first.stock.total, 3);
      expect(session.state.version, s.version + 1);
      expect(find.widgetWithText(TvButton, 'City'), findsNothing);
      expect(find.widgetWithText(TvButton, 'Weapon'), findsOneWidget);
      await point(at);
      await press('Build weapon');
      expect(session.state.territories[at].weapon, isTrue);
      expect(session.state.players.first.stock.total, 1);
      expect(session.state.version, s.version + 2);
      expect(find.widgetWithText(TvButton, 'Weapon'), findsNothing);
      expect(find.widgetWithText(TvButton, 'Done building'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('gamepad can cancel placement, return to the same item and build a boat with timber', (tester) async {
    tvScreen(tester);
    final s = conquest()..phase = 'development';
    final mine = territoriesOf(s, 0);
    for (final t in mine) {
      s.territories[t].boats.clear();
    }
    s.players.first
      ..stock = Stock(0, 1, 1, 3)
      ..stockpile = mine.first;
    final session = Session(s);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester);
    Future<void> press(LogicalKeyboardKey k) async {
      await key(tester, k);
      await settle(tester);
    }

    expect(find.widgetWithText(TvButton, 'City'), findsNothing);
    expect(find.widgetWithText(TvButton, 'Weapon'), findsOneWidget);
    expect(find.widgetWithText(TvButton, 'Boat'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.gameButtonA);
    expect(find.text('Place a boat'), findsOneWidget);
    await press(LogicalKeyboardKey.gameButtonB);
    await press(LogicalKeyboardKey.gameButtonA);
    expect(find.text('Place a boat'), findsOneWidget);
    final map = tester.widget<MapView>(find.byType(MapView));
    expect(map.highlight.selectable, mine.where((t) => canPlace(s, 0, 'boat', t)).toSet());
    await press(LogicalKeyboardKey.gameButtonA);
    expect(find.text('Build a boat'), findsOneWidget);
    expect(session.state.version, s.version);
    await press(LogicalKeyboardKey.gameButtonA);
    expect(session.state.territories[map.cursor].boats, hasLength(1));
    expect(session.state.players.first.stock.timber, 0);
    expect(find.widgetWithText(TvButton, 'Boat'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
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
