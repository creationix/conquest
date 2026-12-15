import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/guide_diagram.dart';
import 'package:conquest_tv/ui/rules_view.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show loadFonts, key;

void main() {
  setUpAll(loadFonts);
  testWidgets('TV opens the comparison and OK selects a guide without changing the game', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.reset);
    InputMode.keyboard.value = true;
    await tester.pumpWidget(
      WidgetsApp(
        color: bg,
        debugShowCheckedModeBanner: false,
        textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
        builder: (_, _) => RulesView(onClose: () {}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Choose a level'), findsOneWidget);
    expect(find.text('Expert'), findsOneWidget);
    expect(tester.getSize(find.byType(RulesView)), const Size(960, 540));
    await key(tester, LogicalKeyboardKey.arrowDown, 2);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('How to play · Advanced'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight, 8);
    await tester.pump(const Duration(milliseconds: 1800));
    expect(find.text('Across the water'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Counting strength'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('Topics'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowUp, 8);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('Choose a level'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('phone and tablet guide follows the game, pauses and respects reduced motion', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    InputMode.keyboard.value = false;
    addTearDown(() => InputMode.keyboard.value = true);
    final s = Settings(level: 1, citiesToWin: 0, chance: 'low');
    for (final size in [const Size(320, 568), const Size(740, 350), const Size(768, 1024)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        WidgetsApp(
          color: bg,
          debugShowCheckedModeBanner: false,
          textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
          builder: (_, _) => RulesView(key: ValueKey(size), settings: s, onClose: () {}),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('How to play · Beginner'), findsOneWidget);
      expect(find.text('Levels'), findsNothing);
      expect(find.text('How to win · Domination'), findsOneWidget);
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Play'));
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        expect(find.text('Trading'), findsNothing);
        expect(find.text('Across the water'), findsNothing);
        await tester.tap(find.text('Next  ›'));
        await tester.pump(const Duration(milliseconds: 1900));
      }
      expect(find.text('How to win · Domination'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(
      WidgetsApp(
        color: bg,
        debugShowCheckedModeBanner: false,
        textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
        builder: (_, _) => MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: RulesView(settings: s, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GuideDiagram), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
  });
}
