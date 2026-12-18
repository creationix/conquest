// The harbor illustration behind the title menu, brought to life by
// shaders/harbor.frag. It shows the still picture until the shader and its
// pictures are ready, if the shader can't load, and when the system asks
// for less motion.

import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _image = 'assets/harbor.jpg';
const _mask = 'assets/harbor_mask.png';

/// Seconds in one loop of the animation: harbor.frag's LOOP.
const _loop = 24.0;

class Harbor extends StatefulWidget {
  /// Where the picture sits when it's cropped to fill the space, as for [BoxFit.cover].
  final Alignment alignment;
  const Harbor({super.key, this.alignment = Alignment.center});

  /// Off in tests, whose screenshots need the still picture: the shader loads
  /// on its own time and moves with the clock.
  static var animate = true;

  @override
  State<Harbor> createState() => _HarborState();
}

/// The shader and both pictures, loaded once and shared by every title screen.
class _Scene {
  final ui.FragmentProgram program;
  final ui.Image image, mask;
  _Scene(this.program, this.image, this.mask);

  static Future<_Scene?>? _loading;
  static Future<_Scene?> load() => _loading ??= () async {
    try {
      final [program, image, mask] = await Future.wait<Object>([
        ui.FragmentProgram.fromAsset('shaders/harbor.frag'),
        _decode(_image),
        _decode(_mask),
      ]);
      return _Scene(program as ui.FragmentProgram, image as ui.Image, mask as ui.Image);
    } catch (e) {
      debugPrint('harbor: showing the still picture ($e)');
      return null;
    }
  }();

  static Future<ui.Image> _decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return (await codec.getNextFrame()).image;
  }
}

class _HarborState extends State<Harbor> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier(0.0);
  _Scene? _scene;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (!Harbor.animate) return;
    _Scene.load().then((scene) {
      if (!mounted || scene == null) return;
      setState(() {
        _scene = scene;
        _shader = scene.program.fragmentShader();
      });
    });
  }

  void _tick(Duration elapsed) => _time.value = (elapsed.inMicroseconds / 1e6) % _loop;

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene, shader = _shader;
    final still = MediaQuery.disableAnimationsOf(context);
    if (scene == null || shader == null || still) {
      if (_ticker.isActive) _ticker.stop();
      return Image(image: const AssetImage(_image), fit: BoxFit.cover, alignment: widget.alignment, excludeFromSemantics: true);
    }
    if (!_ticker.isActive) _ticker.start();
    return CustomPaint(painter: _HarborPainter(scene, shader, widget.alignment, _time), size: Size.infinite);
  }
}

class _HarborPainter extends CustomPainter {
  final _Scene scene;
  final ui.FragmentShader shader;
  final Alignment alignment;
  final ValueNotifier<double> time;
  _HarborPainter(this.scene, this.shader, this.alignment, this.time) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    // Cover the space as BoxFit.cover would, cropping by the alignment.
    final image = Size(scene.image.width.toDouble(), scene.image.height.toDouble());
    final scale = size.width / image.width > size.height / image.height ? size.width / image.width : size.height / image.height;
    final rect = alignment.inscribe(image * scale, Offset.zero & size);
    shader
      ..setFloat(0, rect.left)
      ..setFloat(1, rect.top)
      ..setFloat(2, rect.width)
      ..setFloat(3, rect.height)
      ..setFloat(4, time.value)
      ..setImageSampler(0, scene.image)
      ..setImageSampler(1, scene.mask);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_HarborPainter old) => old.scene != scene || old.alignment != alignment;
}
