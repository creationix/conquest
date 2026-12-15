import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'widgets.dart';

enum Example {
  city('Four gold build one city.'),
  store('Move the stockpile away from the border.'),
  harvest('A nearby city doubles the gold from this site.'),
  swap('Trade spare timber for iron.'),
  capture('Capture a land to claim its city.'),
  ride('A horse can travel two lands.'),
  sail('A boat crosses the sea to a rival coast.'),
  siege('One piece disappears. The land stays red.'),
  haul('Move a catapult one land at a time.');

  final String caption;
  const Example(this.caption);
}

class GuideDiagram extends StatefulWidget {
  final Example example;
  const GuideDiagram({super.key, required this.example});
  @override
  State<GuideDiagram> createState() => _GuideDiagramState();
}

class _GuideDiagramState extends State<GuideDiagram> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 4800));
  bool paused = false;
  void _run() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = .78;
    } else if (paused) {
      _clock.stop();
    } else {
      _clock.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(GuideDiagram old) {
    super.didUpdateWidget(old);
    if (widget.example != old.example) {
      _clock.value = 0;
      paused = false;
      _run();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xff103747),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: line),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AspectRatio(
            aspectRatio: 2.12,
            child: RepaintBoundary(child: CustomPaint(painter: _Scene(widget.example, _clock))),
          ),
        ),
        Container(
          color: panel,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(widget.example.caption, style: tBody)),
              if (!MediaQuery.disableAnimationsOf(context))
                Semantics(
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => paused = !paused);
                      _run();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(paused ? 'Play' : 'Pause', style: tMuted.copyWith(color: accentHi)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

// Only the diagram repaints. The same paths and lord colors are used on the board.
class _Scene extends CustomPainter {
  final Example example;
  final Animation<double> time;
  _Scene(this.example, this.time) : super(repaint: time);
  @override
  bool shouldRepaint(_Scene old) => old.example != example || old.time != time;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 360, size.height / 170);
    final p = Paint();
    final t = Curves.easeInOut.transform(((time.value - .12) / .58).clamp(0.0, 1.0));
    const a = Offset(72, 93), b = Offset(180, 93), d = Offset(288, 93);
    final sea = example == Example.sail || example == Example.siege || example == Example.swap;
    final rival = sea || example == Example.capture || example == Example.store;
    for (int i = 0; i < 6; i++) {
      for (int j = 0; j < 4; j++) {
        final x = 12.0 + i * 60 + (j % 2) * 15;
        final y = 21.0 + j * 42;
        c.drawPath(
          Path()
            ..moveTo(x, y)
            ..quadraticBezierTo(x + 5, y + 5, x + 10, y)
            ..quadraticBezierTo(x + 15, y + 5, x + 20, y),
          p
            ..color = const Color(0x375bb9d6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
    final blue = lordFill(1), red = lordFill(0);
    void land(Path path, Color color) {
      c.drawPath(
        path.shift(const Offset(0, 5)),
        p
          ..style = PaintingStyle.fill
          ..color = const Color(0x99071621),
      );
      c.drawPath(path, p..color = Color.lerp(bg, color, .64)!);
      c.drawPath(
        path,
        p
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2
          ..color = color,
      );
    }

    land(
      Path()
        ..moveTo(14, 91)
        ..lineTo(35, 47)
        ..lineTo(93, 34)
        ..lineTo(122, 48)
        ..lineTo(134, 78)
        ..lineTo(119, 111)
        ..lineTo(127, 138)
        ..lineTo(63, 149)
        ..lineTo(26, 132)
        ..close(),
      blue,
    );
    if (!sea) {
      land(
        Path()
          ..moveTo(122, 48)
          ..lineTo(181, 26)
          ..lineTo(236, 45)
          ..lineTo(224, 85)
          ..lineTo(241, 119)
          ..lineTo(211, 148)
          ..lineTo(127, 138)
          ..lineTo(119, 111)
          ..lineTo(134, 78)
          ..close(),
        blue,
      );
    }
    land(
      Path()
        ..moveTo(236, 45)
        ..lineTo(298, 36)
        ..lineTo(334, 61)
        ..lineTo(346, 110)
        ..lineTo(313, 144)
        ..lineTo(241, 119)
        ..lineTo(224, 85)
        ..close(),
      rival ? Color.lerp(red, blue, example == Example.capture ? t : 0)! : blue,
    );
    void token(String name, Offset at, {double scale = 1, Color color = textColor}) {
      if (scale <= 0) return;
      c.drawCircle(
        at,
        22 * scale,
        p
          ..style = PaintingStyle.fill
          ..color = bg,
      );
      c.drawCircle(
        at,
        22 * scale,
        p
          ..style = PaintingStyle.stroke
          ..color = color
          ..strokeWidth = 1.5,
      );
      paintIcon(c, name, at, 29 * scale, color);
    }

    Offset along(Offset from, Offset to, double f, [double height = 0]) => Offset.lerp(from, to, f)! - Offset(0, height * 4 * f * (1 - f));
    void trail(Offset from, Offset to, [double height = 0]) {
      for (int i = 1; i < 14; i++) {
        c.drawCircle(
          along(from, to, i / 14, height),
          2,
          p
            ..style = PaintingStyle.fill
            ..color = accentHi,
        );
      }
    }

    switch (example) {
      case Example.city:
        for (int i = 0; i < 4; i++) {
          token('gold', along(Offset(66 + i * 76, 66), b, t), scale: .72 * (1 - t), color: accent);
        }
        token('city', b, scale: t, color: accentHi);
      case Example.harvest:
        token('city', a);
        token('gold', b, color: accent);
        token('stockpile', d);
        for (final dy in [-18.0, 18.0]) {
          paintIcon(c, 'gold', along(b, d, t) + Offset(0, dy * math.sin(t * math.pi)), 20, accent);
        }
      case Example.swap:
        token('stockpile', a);
        token('stockpile', d);
        for (final (from, to, name, h) in [(a, d, 'timber', 48.0), (d, a, 'iron', -48.0)]) {
          trail(from, to, h);
          token(name, along(from, to, t, h), scale: .78, color: goodColors[name]!);
        }
      case Example.siege:
        trail(a, d, 66);
        token('catapult', a);
        token('city', d, scale: 1 - ((t - .93) / .07).clamp(0.0, 1.0));
        c.drawCircle(
          along(a, d, t, 66),
          6,
          p
            ..style = PaintingStyle.fill
            ..color = accentHi,
        );
        if (t > .96) {
          c.drawCircle(
            d,
            26,
            p
              ..style = PaintingStyle.stroke
              ..color = accent
              ..strokeWidth = 2,
          );
        }
      case Example.capture:
        trail(b, d);
        token('city', d);
        token('horse', along(b, d, t) - Offset(0, 36 * t), scale: .78);
      case Example.store:
        trail(b, a);
        token('stockpile', along(b, a, t), color: accentHi);
        token('shield', d);
      case Example.ride:
      case Example.haul:
      case Example.sail:
        final end = example == Example.haul ? b : d;
        trail(a, end);
        token(
          example == Example.haul
              ? 'catapult'
              : example == Example.sail
              ? 'boat'
              : 'horse',
          along(a, end, t),
          color: accentHi,
        );
    }
  }
}
