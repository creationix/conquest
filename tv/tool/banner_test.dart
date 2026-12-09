// Renders the Android TV home-screen banner (320x180 dp, drawn at xhdpi):
//   flutter test tool/banner_test.dart --update-goldens

import 'package:conquest_tv/ui/icons.dart';
import 'package:conquest_tv/ui/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/ui_test.dart' show loadFonts;

void main() {
  testWidgets('banner', (tester) async {
    await loadFonts();
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          // Laid out at 320x180 dp, scaled up to xhdpi pixels.
          child: FittedBox(
            child: SizedBox(
              width: 320,
              height: 180,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(center: Alignment(0.5, -0.6), radius: 1.4, colors: [Color(0xff1f5566), bg]),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: const BoxDecoration(color: accent, shape: BoxShape.circle),
                      child: const Center(child: GameIcon('city', size: 46, color: Color(0xff2a1a05))),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Conquest',
                            style: TextStyle(fontFamily: 'Roboto', fontSize: 36, fontWeight: FontWeight.w900, color: textColor, height: 1),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Land, wealth and war',
                            style: TextStyle(fontFamily: 'Roboto', fontSize: 16, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('../android/app/src/main/res/drawable-xhdpi/banner.png'));
  });
}
