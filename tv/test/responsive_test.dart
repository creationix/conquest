import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/main.dart';
import 'package:conquest_tv/ui/rules_view.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_test.dart' show loadFonts, settle;

void main() {
  setUpAll(loadFonts);
  setUp(() => Store.findChannel = () async => 'store');
  test('guide follows level, surviving lords, target and chance', () {
    String guide(int level, {int lords = 4}) => rulesFor(
      Settings(level: level, citiesToWin: 5, chance: 'low'),
      lords: lords,
    ).join().toLowerCase();
    expect(rulesFor(null).map((r) => r.$1), containsAllInOrder(['Beginner', 'Intermediate', 'Advanced', 'Expert']));
    expect(guide(1), isNot(contains('computer styles')));
    expect(rulesFor(Settings(citiesToWin: 0)).join(), contains('Computer styles'));
    expect(guide(1), contains('5 cities'));
    for (final word in ['iron', 'trading', 'boat', 'coin toss', 'skipped']) {
      expect(guide(1), isNot(contains(word)));
    }
    expect(guide(2), contains('trading'));
    expect(guide(2, lords: 2), isNot(contains('trading')));
    expect(guide(2), isNot(contains('boat')));
    expect(guide(3), contains('boat'));
    expect(guide(3), isNot(contains('move one piece')));
    expect(guide(4), contains('move one piece'));
  });

  testWidgets('touch guide, settings and map survive rotation and tablet resizing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    InputMode.keyboard.value = false;
    InputMode.touch.value = true;
    addTearDown(() {
      tester.view.reset();
      InputMode.keyboard.value = true;
      InputMode.touch.value = false;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpWidget(const ConquestApp());
    await settle(tester);
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await settle(tester);
      await tester.tap(find.text(label));
      await settle(tester);
    }

    expect(find.text('How to play').hitTestable(), findsOneWidget);
    expect(find.text('New game').hitTestable(), findsOneWidget);
    await tap('How to play');
    await tap('Close');
    await tap('New game');
    await tester.tap(find.text('‹').at(1));
    await settle(tester);
    expect(find.text('Choose at least two lords'), findsNothing);
    expect(find.text('Person'), findsNWidgets(2));
    await tester.tap(find.text('›').at(1));
    await settle(tester);
    // Green and Blue can use different search depths in the same game.
    Future<void> step(String row, String arrow) async {
      final button = find.descendant(of: find.byKey(ValueKey(row)), matching: find.text(arrow));
      await tester.ensureVisible(button);
      await settle(tester);
      await tester.tap(button);
      await settle(tester);
    }

    expect(find.byKey(const ValueKey('style-1')), findsNothing);
    expect(find.text('Strategic'), findsNWidgets(2));
    await step('skill-1', '‹');
    await step('skill-2', '›');
    await step('seat-1', '›'); // Off
    expect(find.text('Blue skill'), findsNothing);
    await step('seat-1', '›'); // Person
    expect(find.text('Blue skill'), findsNothing);
    await step('seat-1', '›'); // Computer again
    expect(find.text('Casual'), findsOneWidget);
    expect(find.text('Expert'), findsOneWidget);
    expect(Store.loadLobby().players.map((p) => p.aiDepth), [2, 1, 3]);
    for (final goal in ['3 cities', '4 cities', '5 cities', '6 cities']) {
      await tap(goal);
    }
    expect(find.text('Domination'), findsOneWidget);
    expect(Store.loadLobby().settings.domination, isTrue);
    expect(find.text('Builder'), findsNWidgets(2));
    await step('style-2', '›');
    expect(find.text('Builder'), findsOneWidget);
    expect(find.text('Rival'), findsOneWidget);
    final styles = [Personality.balanced, Personality.builder, Personality.rival];
    expect(Store.loadLobby().players.map((p) => p.personality), styles);
    // Captions can wrap, but each selector stays in the trailing column.
    for (final size in [const Size(360, 640), const Size(768, 1024), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      await settle(tester);
      final x = tester.getCenter(find.text('Domination')).dx;
      for (final (label, value) in [
        ('Level', 'Intermediate'),
        ('Chance', 'Medium'),
        ('Victory', 'Domination'),
        ('Resources', 'Normal'),
        ('Lands', 'Take turns'),
      ]) {
        final name = tester.getRect(find.text(label));
        final selection = tester.getRect(find.text(value).first);
        expect(selection.center.dx, closeTo(x, 1), reason: label);
        expect(selection.left, greaterThan(name.right), reason: label);
      }
    }
    tester.view.physicalSize = const Size(360, 640);
    await settle(tester);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Anchors Aweigh'), findsNothing);
    // Both setup actions stay visible while editing the last setting.
    await tester.ensureVisible(find.text('Sound'));
    await settle(tester);
    expect(find.text('Start the game').hitTestable(), findsOneWidget);
    expect(find.text('Back').hitTestable(), findsOneWidget);
    await tap('Start the game');
    expect(Store.loadGame(Store.games().first.id)!.players.map((p) => p.aiDepth), [2, 1, 3]);
    expect(Store.loadGame(Store.games().first.id)!.players.map((p) => p.personality), styles);
    final board = find.byType(InteractiveViewer);
    final center = tester.getCenter(board);
    final left = await tester.startGesture(center - const Offset(30, 0), pointer: 1);
    final right = await tester.startGesture(center + const Offset(30, 0), pointer: 2);
    for (var i = 0; i < 5; i++) {
      await left.moveBy(const Offset(-10, 0));
      await right.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await left.up();
    await right.up();
    await settle(tester);
    expect(tester.widget<InteractiveViewer>(board).transformationController!.value.getMaxScaleOnAxis(), greaterThan(1));
    await tester.tap(find.text('Fit map'));
    await settle(tester);
    expect(tester.widget<InteractiveViewer>(board).transformationController!.value.isIdentity(), isTrue);
    expect(find.text('Fit map'), findsNothing);
    for (final size in [const Size(360, 640), const Size(780, 360), const Size(768, 1024), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      await settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tap('Menu');
      await tap('How to play');
      expect(find.textContaining('How to play ·'), findsOneWidget);
      expect(find.text('How to win · Domination'), findsOneWidget);
      await tap('Close');
      await tap('Resume');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
