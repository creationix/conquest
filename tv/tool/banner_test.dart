// Check the packaged artwork without replacing the TV launcher banner.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Android TV banner is a 320×180 dp xhdpi image', (tester) async {
    await tester.runAsync(() async {
      final bytes = File('android/app/src/main/res/drawable-xhdpi/banner.png').readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (640, 360));
      image.dispose();
      codec.dispose();
    });
  });
}
