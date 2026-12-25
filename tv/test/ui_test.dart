// Drives the TV interface with remote keys (arrows, OK, Back) and renders
// screenshots of each screen to test/screens/ (run with --update-goldens).

import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/names.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/main.dart';
import 'package:conquest_tv/ui/feedback.dart';
import 'package:conquest_tv/ui/game_screen.dart';
import 'package:conquest_tv/ui/harbor.dart';
import 'package:conquest_tv/ui/map_view.dart' show MapView, harvestSteps, harvestStepMs;
import 'package:conquest_tv/ui/session.dart';
import 'package:conquest_tv/ui/setup_screen.dart' show TitleScreen;
import 'package:conquest_tv/ui/store.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter'}/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']) {
    final file = File('$dir/$f');
    if (file.existsSync()) loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
  await (FontLoader('Gelasio')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Gelasio-Medium.ttf').readAsBytesSync())))).load();
}

/// A 1080p TV: 960x540 logical pixels at 2x.
void tvScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

Future<void> key(WidgetTester tester, LogicalKeyboardKey k, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(k);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> settle(WidgetTester tester, [int ms = 400]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  focusIsSomewhere();
}

/// In a game, focus is always on one thing that is there to be seen: the
/// map or one control, never lost to nothing (one at most is Flutter's own rule).
void focusIsSomewhere() {
  if (find.byType(GameScreen).evaluate().isEmpty) return;
  final f = FocusManager.instance.primaryFocus;
  expect(f, isNotNull, reason: 'nothing has focus');
  expect(f, isNot(isA<FocusScopeNode>()), reason: 'focus fell back to a scope: ${f?.debugLabel}');
  expect(f!.context?.mounted, isTrue, reason: 'focus is on something no longer shown');
}

/// Compared only on a Mac, where they're made: text is drawn differently on Linux.
Future<void> shot(String name) async {
  if (Platform.isMacOS) await expectLater(find.byType(WidgetsApp).first, matchesGoldenFile('screens/$name.png'));
}

// Replay legal openings recorded with cc9eb15 so changes to AI strategy
// don't change the positions used for pixel comparisons.
final _openings = jsonDecode(File('test/ui_actions.json').readAsStringSync()) as Map<String, dynamic>;

GameState _screenPosition(Settings settings, int players, bool Function(GameState) until) {
  var s = createGame(settings, [for (var i = 0; i < players; i++) PlayerSetup(colors[i].name, i, true)]);
  for (final move in _openings[settings.seed] as List) {
    if (until(s)) break;
    s = apply(s, Action.fromJson(move as Map<String, dynamic>));
  }
  expect(until(s), isTrue, reason: 'Opening did not reach the requested screen');
  s.players[0].ai = false;
  return s;
}

/// A game played by the computer until `until` holds, then handed to Red.
GameState gameAt(Settings settings, int players, bool Function(GameState) until) {
  var s = createGame(settings, [for (var i = 0; i < players; i++) PlayerSetup(colors[i].name, i, true)]);
  for (var i = 0; i < 3000 && !until(s); i++) {
    s = stepAi(s) ?? s;
  }
  s.players[0].ai = false;
  return s;
}

Widget gameApp(Session session) => WidgetsApp(
  color: accent,
  debugShowCheckedModeBanner: false,
  textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
  builder: (context, _) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(center: Alignment(0.4, -0.75), radius: 1.3, colors: [Color(0xff174452), bg]),
    ),
    child: GameScreen(session: session, onExit: () {}, onRematch: () {}),
  ),
);

void main() {
  setUpAll(loadFonts);
  Harbor.animate = false;
  setUp(() async {
    seedRandom = Random(7);
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    Store.channel = 'store';
    Store.findChannel = () async => 'store';
  });

  testWidgets('title, setup, then a game started and played with the remote', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(const ConquestApp());
    await settle(tester);
    await tester.runAsync(() => precacheImage(const AssetImage('assets/harbor.jpg'), tester.element(find.byType(TitleScreen))));
    await settle(tester);
    await shot('1-title');

    await key(tester, LogicalKeyboardKey.select); // New game
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowDown, 2); // Red, Blue
    await key(tester, LogicalKeyboardKey.arrowRight); // Blue: Computer -> Off
    await key(tester, LogicalKeyboardKey.arrowLeft); // back to Computer
    await key(tester, LogicalKeyboardKey.arrowUp, 2);
    await settle(tester);
    await shot('2-setup');

    await key(tester, LogicalKeyboardKey.select); // Start the game
    await settle(tester, 600);
    final home = tester.state(find.byType(Home));
    expect(home, isNotNull);
    // Let the computer lords pick until it's Red's turn.
    for (var i = 0; i < 40; i++) {
      await settle(tester, 500);
      if (find.textContaining('Red, claim a land').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('Red, claim a land'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await settle(tester);
    await shot('3-select');
    // With the remote the panel only describes the land: no buttons to wander to.
    expect(find.byType(TvButton), findsNothing);
    await key(tester, LogicalKeyboardKey.select); // OK on the map claims it
    await settle(tester, 300);
    expect(find.textContaining('Red, claim a land'), findsNothing);
    await settle(tester, 1500);
  });

  testWidgets('conquest: point at a land, see the odds, attack', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 3,
      chance: 'high',
      selection: 'deal',
      seed: 'TVTEST',
      map: MapChoice(size: 'medium'),
    );
    final s = _screenPosition(settings, 3, (s) => s.year >= 2 && s.phase == 'conquest' && currentPlayer(s) == 0);
    final session = Session(s);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    // The turn starts in the panel's menu.
    expect(find.text('Plan an attack'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select); // Plan an attack: to the map
    await settle(tester);
    expect(find.text('Choose a land to attack'), findsOneWidget);
    // The cursor starts on the best target; moving it only looks.
    await key(tester, LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(find.byWidgetPredicate((w) => w is TvButton && w.icon == 'swords'), findsNothing);
    await key(tester, LogicalKeyboardKey.select); // OK chooses the target: one button per way to attack
    await settle(tester);
    await shot('4-conquest');
    expect(find.byWidgetPredicate((w) => w is TvButton && w.icon == 'swords'), findsWidgets);
    final before = session.state.version;
    await key(tester, LogicalKeyboardKey.select); // the first way to attack
    await settle(tester, 300);
    if (find.textContaining('choose a side').evaluate().isEmpty) expect(session.state.version, greaterThan(before));
    await settle(tester, 900);
    await shot('5-battle');
    // Back opens the menu, and Back closes it.
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('GAME SETTINGS'), findsOneWidget);
    await shot('6-menu');
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('GAME SETTINGS'), findsNothing);
    session.close();
  });

  testWidgets('focus in the panel is never lost, and only one button is lit', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'TRADE1',
      map: MapChoice(size: 'small'),
    );
    final session = Session(_screenPosition(settings, 4, (s) => s.year >= 3 && s.phase == 'development' && currentPlayer(s) == 0));
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    final buttons = tester.widgetList<TvButton>(find.byType(TvButton)).map((b) => b.label).toList();
    expect(buttons.last, 'Done building');
    expect(buttons.first, isIn(['City', 'Weapon']));
    await key(tester, LogicalKeyboardKey.arrowDown, buttons.length - 1);
    await settle(tester);
    bool lit(String label) => tester.widget<FocusFrame>(find.descendant(of: find.widgetWithText(TvButton, label), matching: find.byType(FocusFrame))).focused;
    expect(lit('Done building'), isTrue);
    expect(lit(buttons.first), isFalse);
    // The focused button goes away (as when the panel changes under it):
    // focus comes back to one button instead of to nothing.
    FocusManager.instance.primaryFocus!.unfocus();
    await settle(tester);
    expect(lit(buttons.first), isTrue);
    expect(lit('Done building'), isFalse);
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('development and trading prompts', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'TRADE1',
      map: MapChoice(size: 'small'),
    );
    final dev = _screenPosition(settings, 4, (s) => s.year >= 3 && s.phase == 'development' && currentPlayer(s) == 0);
    var session = Session(dev);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    await shot('7-develop');
    final item = affordable(dev, 0).first;
    final label = item == 'city' ? 'City' : 'Weapon';
    expect(find.widgetWithText(TvButton, label), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Place a $item'), findsOneWidget);
    expect(find.byType(StockView), findsOneWidget);
    final map = tester.widget<MapView>(find.byType(MapView));
    expect(map.highlight.selectable, territoriesOf(dev, 0).where((t) => canPlace(dev, 0, item, t)).toSet());
    expect(map.highlight.selectable, contains(map.cursor));
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Build a $item'), findsOneWidget);
    await shot('7b-develop-options');
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('Place a $item'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.widgetWithText(TvButton, label), findsOneWidget);
    expect(session.state.version, dev.version);
    session.close();

    final trade = _screenPosition(settings, 4, (s) => s.year >= 2 && s.phase == 'trade');
    session = Session(trade);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    await key(tester, LogicalKeyboardKey.arrowDown, 2);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await settle(tester);
    await shot('8-trade');
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('choosing the land the stockpile is on leaves it there', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'SHIPKID',
      map: MapChoice(size: 'small'),
    );
    final s = _screenPosition(settings, 3, (s) => s.year >= 2 && s.phase == 'shipment' && currentPlayer(s) == 0 && territoriesOf(s, 0).length > 2);
    final session = Session(s);
    final before = s.players[0].stockpile;
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    await key(tester, LogicalKeyboardKey.select); // Move stockpile
    await settle(tester);
    expect(find.text('Move your stockpile'), findsOneWidget);
    // The crosshair starts on the stockpile's own land: OK there leaves it.
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Move your stockpile'), findsNothing);
    expect(find.text('Move stockpile'), findsOneWidget);
    expect(session.state.players[0].stockpile, before);
    expect(session.state.phase, 'shipment');
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('exploring where the stockpile could go and pressing OK moves nothing yet', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'SHIPKID',
      map: MapChoice(size: 'small'),
    );
    final s = _screenPosition(settings, 3, (s) => s.year >= 2 && s.phase == 'shipment' && currentPlayer(s) == 0 && territoriesOf(s, 0).length > 2);
    final session = Session(s);
    final before = s.players[0].stockpile;
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    await key(tester, LogicalKeyboardKey.select); // Move stockpile
    await settle(tester);
    expect(find.text('Move your stockpile'), findsOneWidget);
    // Steer off the stockpile onto another land of Red's, then OK.
    final names = territoryNames(hashSeed(s.settings.seed), s.territories.length);
    final others = territoriesOf(s, 0).where((t) => t != before).toList();
    int? onOther() => others.where((t) => find.text(names[t]).evaluate().isNotEmpty).firstOrNull;
    // Each way in turn from the stockpile, starting over (Back, then Move
    // stockpile again) when a way leads nowhere of Red's.
    for (final way in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowUp]) {
      for (var i = 0; i < 8 && onOther() == null; i++) {
        await key(tester, way);
        await settle(tester, 50);
      }
      if (onOther() != null) break;
      await key(tester, LogicalKeyboardKey.escape);
      await settle(tester);
      await key(tester, LogicalKeyboardKey.select);
      await settle(tester);
    }
    expect(onOther(), isNotNull);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    // OK only chose the land: the panel asks, and nothing has moved.
    expect(find.textContaining('Move it to'), findsOneWidget);
    expect(find.text("Don't move it"), findsOneWidget);
    expect(session.state.players[0].stockpile, before);
    expect(session.state.phase, 'shipment');
    await shot('9-ship-confirm');
    await key(tester, LogicalKeyboardKey.arrowDown, 2); // Don't move it
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('End shipment'), findsOneWidget);
    expect(session.state.players[0].stockpile, before);
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('the recap at the hand-off starts where your last turn ended', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'RECAP2',
      map: MapChoice(size: 'small'),
    );
    final s = gameAt(settings, 2, (s) => s.year >= 2 && s.phase == 'development' && currentPlayer(s) == 0);
    s.players[1].ai = false;
    s.players[0].stock = Stock(9, 9, 9, 9);
    final session = Session(s);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    expect(find.textContaining("I'm Red"), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    // Red builds a city, then ends the turn: Red saw all of that.
    final at = territoriesOf(session.state, 0).firstWhere((t) => canPlace(session.state, 0, 'city', t));
    final pay = recipes(settings.level, 'city').firstWhere((r) => canPay(session.state.players[0].stock, r.cost)).pay;
    expect(session.dispatch(Action('build', 0, item: 'city', territory: at, pay: pay)), isNull);
    await settle(tester);
    expect(session.dispatch(Action('done', 0)), isNull);
    await settle(tester);
    // Play on (both lords by the computer's choices) until Red is handed the remote again.
    final redAgain = find.textContaining("I'm Red");
    for (var i = 0; i < 200 && redAgain.evaluate().isEmpty; i++) {
      if (find.text('The harvest comes in, land by land.').evaluate().isNotEmpty) {
        // Nobody plays while the harvest comes in.
      } else if (find.textContaining("I'm Blue").evaluate().isNotEmpty) {
        await key(tester, LogicalKeyboardKey.select);
      } else {
        final st = session.state;
        for (final p in actors(st).where((p) => p >= 0)) {
          final a = chooseAction(st, p);
          if (a == null || session.dispatch(a) != null) session.dispatch(st.phase == 'trade' ? Action('ready', p, ready: true) : Action('done', p));
          break;
        }
      }
      await settle(tester, 100);
    }
    expect(redAgain, findsOneWidget);
    String plain(Widget w) => w is RichText ? w.text.toPlainText() : '';
    expect(find.byWidgetPredicate((w) => plain(w).contains('you built a city')), findsNothing);
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('production comes in one good at a time, before the remote is passed', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 3,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'HARVEST',
      map: MapChoice(size: 'small'),
    );
    final s = _screenPosition(settings, 2, (s) => s.year >= 2 && s.phase == 'development');
    s.players[1].ai = false;
    final session = Session(s);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 300);
    // Both lords finish building: production follows.
    final before = session.state.log.length;
    for (var i = 0; i < 4 && session.state.phase == 'development'; i++) {
      session.dispatch(Action('done', currentPlayer(session.state)));
    }
    await settle(tester, 300);
    final steps = harvestSteps(session.state.log.sublist(before), session.state.order);
    expect(steps.length, greaterThan(3));
    final names = territoryNames(hashSeed(settings.seed), session.state.territories.length);
    const show = 'The harvest comes in, land by land.';
    // Each land has its own turn, one after another.
    for (var i = 0; i < 3; i++) {
      expect(find.text(show), findsOneWidget);
      expect(find.text(names[steps[i].i('territory')]), findsWidgets);
      expect(find.textContaining("I'm "), findsNothing);
      if (i == 2) await shot('10-harvest');
      await settle(tester, harvestStepMs.round());
    }
    // OK skips the rest.
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester, 300);
    expect(find.text(show), findsNothing);
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('a new stockpile is placed like a move, and not offered to move again', (tester) async {
    tvScreen(tester);
    final settings = Settings(
      level: 2,
      chance: 'low',
      selection: 'deal',
      abundance: 'high',
      seed: 'SHIPKID',
      map: MapChoice(size: 'small'),
    );
    final s = _screenPosition(settings, 3, (s) => s.year >= 2 && s.phase == 'shipment' && currentPlayer(s) == 0 && territoriesOf(s, 0).length > 2);
    s.players[0].stockpile = -1; // captured
    s.players[0].stock = Stock(3, 1, 1, 2);
    final session = Session(s);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    expect(find.textContaining('place your stockpile'), findsOneWidget);
    // OK on a land of Red's only chooses it.
    final names = territoryNames(hashSeed(s.settings.seed), s.territories.length);
    for (var i = 0; i < 40 && find.textContaining('Place it in').evaluate().isEmpty; i++) {
      final on = territoriesOf(s, 0).where((t) => find.textContaining(names[t]).evaluate().isNotEmpty);
      if (on.isNotEmpty) {
        await key(tester, LogicalKeyboardKey.select);
        await settle(tester);
        break;
      }
      await key(tester, i % 8 < 4 ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowDown);
      await settle(tester, 50);
    }
    expect(find.textContaining('Place it in'), findsOneWidget);
    expect(find.text('Choose another land'), findsOneWidget);
    expect(session.state.players[0].stockpile, -1);
    await key(tester, LogicalKeyboardKey.select); // Place it
    await settle(tester);
    expect(session.state.players[0].stockpile, greaterThanOrEqualTo(0));
    // Back at shipment, with nothing offering to move it again.
    expect(find.text('End shipment'), findsOneWidget);
    expect(find.text('Move stockpile'), findsNothing);
    expect(find.textContaining('Your stockpile is now in'), findsOneWidget);
    await shot('11-placed');
    session.close();
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4500);
  });

  testWidgets('every game is kept; saved games are continued, renamed and deleted', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(const ConquestApp());
    await settle(tester);

    Future<void> startGame() async {
      await key(tester, LogicalKeyboardKey.select); // Start the game
      await settle(tester, 600);
    }

    Future<void> leaveGame() async {
      for (var i = 0; i < 4 && find.text('Leave this game').evaluate().isEmpty; i++) {
        await key(tester, LogicalKeyboardKey.escape);
        await settle(tester);
      }
      // At the bottom of the menu, past every setting: pressed directly.
      tester.widget<TvButton>(find.widgetWithText(TvButton, 'Leave this game')).onPressed!();
      await settle(tester);
    }

    // A first game, left: straight to the title, kept to continue.
    await key(tester, LogicalKeyboardKey.select); // New game
    await settle(tester);
    await startGame();
    await leaveGame();
    final first = Store.games().single;
    expect(find.text('Continue "${first.name}"'), findsOneWidget);

    // A second game starts without a question, and both are kept.
    await key(tester, LogicalKeyboardKey.arrowDown, 2); // New game
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Start the game'), findsOneWidget);
    await startGame();
    await leaveGame();
    expect(Store.games(), hasLength(2));
    expect(find.text('Saved games (2)'), findsOneWidget);
    await tester.runAsync(() => precacheImage(const AssetImage('assets/harbor.jpg'), tester.element(find.byType(TitleScreen))));
    await settle(tester);
    await shot('saves-2-title');

    // Edit the first: another made-up name, then one typed by hand.
    await key(tester, LogicalKeyboardKey.arrowDown); // Saved games (2)
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await tester.tap(find.widgetWithText(TvButton, 'Edit').last);
    await settle(tester);
    await shot('saves-3-edit');
    await key(tester, LogicalKeyboardKey.select); // Suggest another name
    await settle(tester);
    final suggested = Store.games().firstWhere((g) => g.id == first.id).name;
    expect(suggested, isNot(first.name));
    expect(find.text(suggested), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowDown); // Type a name
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Test night');
    await settle(tester);
    await shot('saves-4-naming');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(Store.games().firstWhere((g) => g.id == first.id).name, 'Test night');

    // Back on the list, the second is deleted, after a yes.
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    await shot('saves-5-list');
    await tester.tap(find.widgetWithText(TvButton, 'Edit').first);
    await settle(tester);
    await tester.tap(find.widgetWithText(TvButton, 'Delete this game'));
    await settle(tester);
    expect(find.textContaining('Delete "'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowDown); // past "Keep it"
    await key(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(Store.games(), [isA<SavedGame>().having((g) => g.id, 'id', first.id)]);
    expect(find.text('Test night'), findsOneWidget);
  });

  testWidgets('sharing: the New game screen has the switch and what is sent, and says so while games are shared', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(const ConquestApp());
    await settle(tester);
    await key(tester, LogicalKeyboardKey.select); // New game
    await settle(tester);
    final notice = find.textContaining('Finished games are shared with Tim');
    expect(Store.sharingChoice, isNull);
    expect(notice, findsNothing, reason: 'an app shares nothing before a yes');
    expect(find.text(sharingSends), findsOneWidget);

    final toggle = find.widgetWithText(TvSpinner<bool>, 'Share finished games');
    await tester.ensureVisible(toggle);
    await settle(tester);
    expect(find.descendant(of: toggle, matching: find.text('Off')), findsOneWidget);
    await tester.tap(find.text('Share finished games'));
    await settle(tester);
    expect(Store.sharing, isTrue);
    expect(find.descendant(of: toggle, matching: find.text('On')), findsOneWidget);
    expect(notice, findsOneWidget);
  });

  testWidgets('feedback: a 1 or a 5 at the end opens the card, chosen, showing what it would send', (tester) async {
    tvScreen(tester);
    final settings = Settings(level: 1, selection: 'deal', seed: 'FEEDBK', map: MapChoice(size: 'small'));
    var s = createGame(settings, [for (var i = 0; i < 2; i++) PlayerSetup(colors[i].name, i, true)]);
    for (var i = 0; i < 4000 && s.phase != 'over'; i++) {
      s = stepAi(s) ?? s;
    }
    expect(s.phase, 'over');
    s.players[0].ai = false;
    final details = gameDetails(s);
    expect(details, startsWith('Game FEEDBK · Level Beginner · '));
    expect(details, contains('Won by '));
    expect(feedbackText(const [], 4, details), 'Rated 4 of 5\n$details');
    expect(feedbackText(['Too hard', 'Confusing'], 2, null), 'Too hard, Confusing');

    final session = Session(s);
    addTearDown(session.close);
    await tester.pumpWidget(gameApp(session));
    await settle(tester, 600);
    await key(tester, LogicalKeyboardKey.escape); // Back, at the end: the game-over card
    await settle(tester);
    expect(find.text('HOW WAS THIS GAME?'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'play again', reason: 'the rating row must not take the focus');

    // The lowest rating asks why, with it chosen and the game's details shown.
    Finder star(int n) => find.descendant(of: find.byType(RatingRow), matching: find.text('$n'));
    await tester.tap(star(1));
    await settle(tester);
    expect(find.text('YOUR RATING'), findsOneWidget);
    expect(tester.widget<FocusFrame>(find.ancestor(of: star(1), matching: find.byType(FocusFrame))).selected, isTrue);
    expect(find.textContaining('Sent with it: $details'), findsOneWidget);

    // Back closes it, and nothing was sent: the row still asks.
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('YOUR RATING'), findsNothing);
    expect(find.text('HOW WAS THIS GAME?'), findsOneWidget);
    expect(star(1), findsOneWidget);
  });

  testWidgets('a tester is asked once to share, with neither answer favoured; leaving is a no', (tester) async {
    tvScreen(tester);
    final question = find.text('Share finished games?');
    Future<void> open(String channel) async {
      Store.findChannel = () async => channel;
      await tester.pumpWidget(ConquestApp(key: UniqueKey()));
      await settle(tester);
    }

    await open('store');
    expect(question, findsNothing);
    expect(Store.sharing, isFalse);

    for (final (answer, choice) in [('Share', true), ('No thanks', false), (null, false)]) {
      SharedPreferences.setMockInitialValues({});
      await Store.init();
      await open('test');
      expect(question, findsOneWidget);
      if (answer == 'Share') await shot('16-ask');
      expect(Store.sharing, isFalse, reason: 'nothing before a yes');
      final buttons = [for (final a in ['Share', 'No thanks']) tester.widget<TvButton>(find.widgetWithText(TvButton, a))];
      expect(buttons.map((b) => b.primary), [false, false]);
      if (answer == null) {
        await key(tester, LogicalKeyboardKey.escape);
      } else {
        await tester.tap(find.text(answer));
      }
      await settle(tester);
      expect(question, findsNothing);
      expect(Store.sharingChoice, choice);
      await open('test');
      expect(question, findsNothing, reason: 'asked once');
    }
  });

  testWidgets('the privacy policy opens from the title and with a remote reads to its end; the feedback has nothing to type', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(const ConquestApp());
    await settle(tester);
    await tester.tap(find.text('Privacy'));
    // The policy is a real file, read outside the test's clock.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.textContaining('Lords of Llewsac is made for all ages'), findsOneWidget);
    await shot('17-privacy');
    await key(tester, LogicalKeyboardKey.arrowDown, 20);
    await settle(tester);
    final close = tester.getRect(find.text('Close'));
    expect(close.bottom, lessThan(540));
    expect(close.top, greaterThan(0));
    await key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('Close'), findsNothing);

    await tester.tap(find.text('Feedback'));
    await settle(tester);
    expect(find.text('Something broke'), findsOneWidget);
    await shot('18-feedback');
    expect(find.byType(EditableText), findsNothing);
  });

  test("the app's privacy policy is the site's", () {
    expect(File('assets/privacy.md').readAsStringSync(), File('../site/privacy.md').readAsStringSync());
  });
}
