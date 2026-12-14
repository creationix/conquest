// Renders every screen and prompt the game can show, at 1080p, for checking
// padding and cut-off text by eye. Not part of the regular tests:
//   flutter test tool/audit_test.dart --update-goldens     (writes build/audit/*.png)

import 'dart:math' show Random;

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/main.dart';
import 'package:conquest_tv/net/relay.dart';
import 'package:conquest_tv/ui/game_screen.dart';
import 'package:conquest_tv/ui/join_screen.dart';
import 'package:conquest_tv/ui/setup_screen.dart';
import 'package:conquest_tv/ui/session.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/ui_test.dart' show loadFonts, tvScreen, key, settle;

final _boundary = GlobalKey();

Future<void> snap(WidgetTester tester, String name) => expectLater(find.byKey(_boundary), matchesGoldenFile('../build/audit/$name.png'));

Widget framed(Widget child) => RepaintBoundary(key: _boundary, child: child);

Widget gameApp(Session session) => screenApp(GameScreen(session: session, onExit: () {}, onRematch: () {}));

Widget screenApp(Widget screen) => framed(
  WidgetsApp(
    color: accent,
    debugShowCheckedModeBanner: false,
    textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
    // Scaled as the app is, so a phone held upright gets its own layout.
    builder: (context, _) => DesignScale(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0.4, -0.75), radius: 1.3, colors: [Color(0xff174452), bg]),
        ),
        child: screen,
      ),
    ),
  ),
);

/// A phone held upright: 1080x2400 at 2.625x.
void phoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

const _names = ['Red', 'Blue', 'Green', 'Yellow', 'Purple', 'Orange', 'Teal'];

/// Play with computer lords until `until` holds; `humans` are then people.
GameState play(Settings settings, int players, bool Function(GameState) until, {List<int> humans = const [0], List<String>? names}) {
  var s = createGame(settings, [for (var i = 0; i < players; i++) PlayerSetup((names ?? _names)[i], i, true)]);
  for (var i = 0; i < 5000 && !until(s); i++) {
    s = stepAi(s) ?? s;
  }
  expect(until(s), isTrue, reason: 'state not reached');
  for (final h in humans) {
    s.players[h].ai = false;
  }
  return s;
}

Future<Session> show(WidgetTester tester, GameState s) async {
  final session = Session(s)..setPaused(true);
  await tester.pumpWidget(gameApp(session));
  await settle(tester, 700);
  return session;
}

Future<void> done(WidgetTester tester, Session session) async {
  session.close();
  await tester.pumpWidget(const SizedBox());
  await settle(tester, 5000);
}

void main() {
  setUpAll(loadFonts);
  setUp(() async {
    seedRandom = Random(3);
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await Store.init();
  });

  testWidgets('held upright on a phone', (tester) async {
    phoneScreen(tester);
    InputMode.keyboard.value = false;
    InputMode.touch.value = true;
    addTearDown(() {
      InputMode.keyboard.value = true;
      InputMode.touch.value = false;
    });
    await tester.pumpWidget(framed(const ConquestApp()));
    await settle(tester);
    await tester.runAsync(() => precacheImage(const AssetImage('assets/harbor.jpg'), tester.element(find.byType(TitleScreen))));
    await settle(tester);
    await snap(tester, 'p1-title');
    await tester.tap(find.text('New game'));
    await settle(tester);
    await snap(tester, 'p2-setup');
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 1000);

    final st = Settings(
      level: 4,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'BOATS9',
      map: MapChoice(size: 'medium', water: 'high'),
    );
    var session = await show(tester, play(st, 4, (s) => s.phase == 'production' && s.placing.contains(0)));
    await snap(tester, 'p3-place');
    await done(tester, session);
    final dev = play(st, 4, (s) => s.year >= 3 && s.phase == 'development' && currentPlayer(s) == 0 && affordable(s, 0).length >= 2);
    dev.players[0].stock = Stock(9, 3, 3, 6);
    session = await show(tester, dev);
    await snap(tester, 'p4-develop');
    await tester.tap(find.text('Build something'));
    await settle(tester);
    await snap(tester, 'p5-develop-where');
    await done(tester, session);
    session = await show(tester, play(st, 4, (s) => s.phase == 'conquest' && currentPlayer(s) == 0 && s.year >= 2));
    await snap(tester, 'p6-conquest');
    await tester.tap(find.text('End turn'));
    await settle(tester);
    await snap(tester, 'p6-end-turn');
    await tester.tap(find.text('Keep playing'));
    await settle(tester);
    await tester.tap(find.text('Menu'));
    await settle(tester);
    await tester.tap(find.text('How to play'));
    await settle(tester);
    await snap(tester, 'p7-expert-guide');
    await tester.tap(find.text('Close'));
    await settle(tester);
    await tester.tap(find.text('Resume'));
    await settle(tester);
    for (final (name, size) in [
      ('p8-phone-landscape', const Size(780, 360)),
      ('p9-tablet-portrait', const Size(768, 1024)),
      ('p10-tablet-landscape', const Size(1024, 768)),
    ]) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
      await settle(tester);
      await snap(tester, name);
    }
    await done(tester, session);
  });

  testWidgets('menus', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(framed(const ConquestApp()));
    await settle(tester);
    await snap(tester, 'a1-title');
    await key(tester, LogicalKeyboardKey.arrowDown, 2); // past Join a game, to How to play
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await snap(tester, 'a2-rules-top');
    await key(tester, LogicalKeyboardKey.arrowDown, 30);
    await settle(tester);
    await snap(tester, 'a3-rules-bottom');
    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.arrowUp, 2);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    // All seven lords playing, then down through every setting.
    await key(tester, LogicalKeyboardKey.arrowDown, 4);
    for (var i = 0; i < 4; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    await settle(tester);
    await snap(tester, 'a4-setup-lords');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await settle(tester);
    await snap(tester, 'a5-setup-level-help');
    await key(tester, LogicalKeyboardKey.arrowDown, 7);
    await key(tester, LogicalKeyboardKey.arrowRight, 3); // classic
    await settle(tester);
    await snap(tester, 'a6-setup-bottom-classic');
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 5000);
  });

  testWidgets('other window shapes: an iPad, a wide window, a tall one', (tester) async {
    for (final (name, size, ratio) in [
      ('z1-ipad', const Size(2048, 1536), 2.0),
      ('z2-wide', const Size(2560, 1080), 1.0),
      ('z3-tall-laptop', const Size(1440, 1100), 1.0),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(framed(const ConquestApp()));
      await settle(tester);
      await snap(tester, '$name-title');
      await tester.pumpWidget(screenApp(SetupScreen(lobby: Lobby.fresh(), onStart: (_) {}, onBack: () {})));
      await settle(tester);
      await snap(tester, '$name-setup');
      final s = play(Settings(level: 4, seed: 'SHAPES'), 4, (s) => s.year >= 4 && currentPlayer(s) == 0 && s.phase == 'conquest');
      final session = await show(tester, s);
      await key(tester, LogicalKeyboardKey.select);
      await settle(tester);
      await snap(tester, '$name-game');
      await key(tester, LogicalKeyboardKey.escape);
      await settle(tester);
      await snap(tester, '$name-menu');
      await done(tester, session);
    }
  });

  testWidgets('joining: a game nearby, the code, this device’s name; going back in', (tester) async {
    final relay = LocalRelay();
    final room = await relay.create();
    room.announce({
      'app': 'conquest',
      'host': 'Big TV',
      'lords': ['Dad', 'Mom', 'Kid', 'Bot'],
      'colors': [1, 0, 2, 3],
    });
    for (final (name, size) in [('a7', null), ('a8-phone', const Size(1080, 2400))]) {
      if (size == null) {
        tvScreen(tester);
      } else {
        phoneScreen(tester);
      }
      await tester.pumpWidget(screenApp(JoinScreen(relay: relay, onPlay: (_) {}, onBack: () {})));
      await settle(tester);
      await snap(tester, '$name-join');
    }
    tvScreen(tester);
    await tester.pumpWidget(
      screenApp(
        TitleScreen(
          games: const [],
          onOpen: (_) {},
          onGames: () {},
          onNew: () {},
          onRules: () {},
          onJoin: () {},
          online: 'QK7P',
          onlineNote: 'Not open now: the device that hosts it can open it again',
          onRejoin: () {},
        ),
      ),
    );
    await settle(tester);
    await snap(tester, 'a9-title-rejoin');
    await tester.pumpWidget(const SizedBox());
    room.close();
    await settle(tester, 1000);
  });

  testWidgets('choosing lands, seven lords, long names', (tester) async {
    tvScreen(tester);
    final names = ['Bartholomew', 'Guinevere', 'Maximilian', 'Clementine', 'Archibald', 'Persephone', 'Theodora'];
    final s = play(
      Settings(
        level: 2,
        seed: 'SEVEN7',
        map: MapChoice(size: 'large'),
      ),
      7,
      (s) => s.phase == 'select' && currentPlayer(s) == 0 && s.version > 10,
      humans: [0, 3],
      names: names,
    );
    final session = await show(tester, s);
    await snap(tester, 'b1-handoff');
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await settle(tester);
    await snap(tester, 'b2-select-seven');
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    await snap(tester, 'b3-menu-seven');
    await done(tester, session);
  });

  testWidgets('stockpile, development, boats', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 4,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'BOATS9',
      map: MapChoice(size: 'medium', water: 'high'),
    );
    var session = await show(tester, play(st, 3, (s) => s.phase == 'production' && s.placing.contains(0)));
    await snap(tester, 'c1-place');
    await done(tester, session);

    final dev = play(st, 3, (s) => s.year >= 3 && s.phase == 'development' && currentPlayer(s) == 0 && affordable(s, 0).length >= 2);
    dev.players[0].stock = Stock(9, 3, 3, 6);
    session = await show(tester, dev);
    await snap(tester, 'c2-develop');
    await key(tester, LogicalKeyboardKey.select); // Build something
    await settle(tester);
    await snap(tester, 'c2-develop-where');
    // Sweep the crosshair across the map, a row at a time, until it is on a
    // land that can take a boat.
    final boatHere = find.textContaining('Boat can go here');
    for (var row = 0; row < 30 && boatHere.evaluate().isEmpty; row++) {
      for (var i = 0; i < 14 && boatHere.evaluate().isEmpty; i++) {
        await key(tester, row.isEven ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft);
        await settle(tester, 50);
      }
      if (boatHere.evaluate().isEmpty) await key(tester, row < 15 ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp);
    }
    expect(boatHere, findsOneWidget);
    await snap(tester, 'c3-develop-preview');
    await key(tester, LogicalKeyboardKey.select); // build here: what to build
    await settle(tester);
    await snap(tester, 'c3-develop-options');
    await key(tester, LogicalKeyboardKey.arrowDown, 2); // toward a boat
    await settle(tester);
    await snap(tester, 'c4-develop-boat');
    await done(tester, session);
  });

  testWidgets('shipment at expert level', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 4,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'SHIP44',
      map: MapChoice(size: 'medium'),
    );
    final s = play(st, 3, (s) => s.phase == 'shipment' && currentPlayer(s) == 0 && s.year >= 3 && territoriesOf(s, 0).any((t) => s.territories[t].horse));
    final session = await show(tester, s);
    await snap(tester, 'd1-ship-kinds');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select); // Move a horse
    await settle(tester);
    await snap(tester, 'd2-ship-which-horse');
    await key(tester, LogicalKeyboardKey.select); // the horse under the cursor
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await settle(tester);
    await snap(tester, 'd2-ship-horse');
    await done(tester, session);
  });

  testWidgets('shipment at beginner level starts with nothing chosen', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 1,
      chance: 'low',
      selection: 'deal',
      seed: 'SHIP11',
      map: MapChoice(size: 'small'),
    );
    final s = play(st, 3, (s) => s.phase == 'shipment' && currentPlayer(s) == 0 && s.year >= 2);
    final session = await show(tester, s);
    await snap(tester, 'd0-ship-beginner');
    await done(tester, session);
  });

  testWidgets('hand-off recap since the last turn', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 2,
      chance: 'high',
      selection: 'deal',
      seed: 'RECAP1',
      map: MapChoice(size: 'small'),
    );
    final s = play(st, 4, (s) => s.year >= 2 && s.phase == 'conquest' && currentPlayer(s) == s.order.first, humans: []);
    final first = s.order.first, second = s.order[2];
    s.players[first].ai = false;
    s.players[second].ai = false;
    final session = await show(tester, s);
    await key(tester, LogicalKeyboardKey.select); // the first person takes the remote
    await settle(tester);
    // Everyone plays (the people too, as the computer would) until the second person is up.
    for (var i = 0; i < 400 && currentPlayer(session.state) != second; i++) {
      final st = session.state.copy();
      for (final p in st.players) {
        p.ai = true;
      }
      final next = nextAi(st);
      if (next == null) break;
      session.dispatch(next.action);
      await tester.pump(const Duration(milliseconds: 20));
    }
    await settle(tester, 700);
    await snap(tester, 'e1-handoff-recap');
    await done(tester, session);
  });

  testWidgets('attack options show where the force comes from', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 3,
      chance: 'high',
      selection: 'deal',
      seed: 'TVTEST',
      map: MapChoice(size: 'medium'),
    );
    final s = play(st, 3, (s) => s.year >= 2 && s.phase == 'conquest' && currentPlayer(s) == 0);
    final session = await show(tester, s);
    await snap(tester, 'e2-conquest-menu');
    await key(tester, LogicalKeyboardKey.select); // Plan an attack
    await key(tester, LogicalKeyboardKey.arrowRight);
    await settle(tester);
    await snap(tester, 'e2-conquest-aim');
    // Steer the crosshair to Eberfell, which a horse can reach: up, then left, until it is under it.
    for (var i = 0; i < 30 && find.text('Eberfell').evaluate().isEmpty; i++) {
      await key(tester, i % 6 == 5 ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp);
      await settle(tester, 50);
    }
    expect(find.text('Eberfell'), findsWidgets);
    await key(tester, LogicalKeyboardKey.select); // the target: Attack! and forces to bring
    await settle(tester);
    await snap(tester, 'e2-attack-target');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select); // Bring a horse: which one, on the map
    await settle(tester);
    await snap(tester, 'e2-attack-which-horse');
    await key(tester, LogicalKeyboardKey.select); // that one (and what it carries, if anything)
    await settle(tester);
    await snap(tester, 'e2-attack-horse-route');
    await done(tester, session);
  });

  testWidgets('trading with offers', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'TRADE2',
      map: MapChoice(size: 'small'),
    );
    final s = play(st, 4, (s) => s.phase == 'trade' && s.year >= 2);
    s.players[0].stock = Stock(5, 4, 0, 6);
    var session = Session(s);
    session.dispatch(Action('offer', 1, to: [0], give: Stock(0, 0, 2), get: Stock(0, 0, 0, 1)));
    session.dispatch(Action('offer', 0, to: [2], give: Stock(2), get: Stock(0, 1)));
    session.close();
    session = await show(tester, session.state);
    await snap(tester, 'e1-trade-offers');
    await key(tester, LogicalKeyboardKey.arrowDown, 20);
    await settle(tester);
    await snap(tester, 'e2-trade-bottom');
    await done(tester, session);
  });

  testWidgets('conquest with neighbors choosing sides', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 3,
      chance: 'high',
      selection: 'deal',
      seed: 'ALLIES',
      map: MapChoice(size: 'medium'),
    );
    bool pending(GameState s) => s.phase == 'conquest' && s.conquest.plan != null && s.conquest.plan!.allies.any((a) => a.side == null);
    // A person attacking, a person next door to answer.
    var s = play(st, 4, pending, humans: []);
    final attacker = currentPlayer(s);
    final ally = s.conquest.plan!.allies.first.player;
    s.players[attacker].ai = false;
    s.players[ally].ai = false;
    var session = await show(tester, s);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await snap(tester, 'f1-attack-ask-neighbor');
    await done(tester, session);
    // The computer attacking, a person asked.
    s = play(st, 4, pending, humans: []);
    s.players[s.conquest.plan!.allies.first.player].ai = false;
    session = await show(tester, s);
    await snap(tester, 'f2-ally');
    await done(tester, session);
    // Waiting on the computer.
    s = play(st, 4, (s) => s.phase == 'conquest' && currentPlayer(s) == 1, humans: [0]);
    session = await show(tester, s);
    await snap(tester, 'f3-waiting');
    await done(tester, session);
  });

  testWidgets('the computer shows what it is considering', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 2,
      chance: 'high',
      selection: 'deal',
      seed: 'ALLIES',
      map: MapChoice(size: 'medium'),
    );
    var s = play(st, 3, (s) => s.phase == 'conquest' && s.conquest.plan == null && currentPlayer(s) == 1, humans: [0]);
    var session = Session(s);
    await tester.pumpWidget(gameApp(session));
    for (var i = 0; i < 40 && session.considering == null; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester, 250);
    await snap(tester, 'h1-considering-attack');
    await done(tester, session);
    s = play(
      Settings(
        level: 2,
        seed: 'PICKS1',
        map: MapChoice(size: 'medium'),
      ),
      3,
      (s) => s.phase == 'select' && currentPlayer(s) == 1 && s.version > 6,
      humans: [0],
    );
    session = Session(s);
    await tester.pumpWidget(gameApp(session));
    for (var i = 0; i < 40 && session.considering == null; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester, 100);
    await snap(tester, 'h2-considering-pick');
    await done(tester, session);
  });

  testWidgets('banners, toasts and the end', (tester) async {
    tvScreen(tester);
    final st = Settings(
      level: 2,
      chance: 'high',
      selection: 'deal',
      seed: 'ENDING',
      map: MapChoice(size: 'small'),
    );
    var s = play(st, 3, (s) => s.phase == 'conquest' && s.year >= 3 && currentPlayer(s) != 0, humans: []);
    s.players[0].ai = false;
    final session = Session(s);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 300);
    // Let the computer play on for a while: battles, a new year.
    for (var i = 0; i < 60 && session.state.phase != 'over'; i++) {
      await settle(tester, 1000);
      if (session.state.phase == 'development' && currentPlayer(session.state) != 0) break;
    }
    await snap(tester, 'g1-banner-toasts');
    session.close();
    // Game over.
    s = play(st, 3, (s) => s.phase == 'over', humans: []);
    final over = Session(s);
    await tester.pumpWidget(gameApp(over));
    await settle(tester, 300);
    await done(tester, over);
  });
}
