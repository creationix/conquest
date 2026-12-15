// Icons as 24x24 SVG path data (the same as the web version's icons.ts),
// parsed into Flutter paths.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

const _icons = {
  'gold': 'M6.5 10.5h11l2.5 6.5h-16ZM2.7 6.3l1.4-1.4 2.6 2.6-1.4 1.4ZM21.3 6.3l-1.4-1.4-2.6 2.6 1.4 1.4ZM11 3h2v4h-2ZM2.5 20.5h19v1.5h-19Z',
  'iron': 'M5 3h14v4h-4.5v10H19v4H5v-4h4.5V7H5Z',
  'coal': 'M8.2 4.2a3.4 3.4 0 1 1 0 6.8 3.4 3.4 0 0 1 0-6.8ZM16.6 9a3.4 3.4 0 1 1 0 6.8 3.4 3.4 0 0 1 0-6.8ZM7 13.6a3.4 3.4 0 1 1 0 6.8 3.4 3.4 0 0 1 0-6.8Z',
  'timber': 'M12 1.8 18 9.4h-3l5.2 6.6h-6.2v5.4h-4v-5.4H3.8L9 9.4H6Z',
  'horses': 'M11 19 10.6 4.5h.8l1.6 14.5ZM9.2 19 4 8.5l.7-.4 6 10.9ZM14.8 19l4.5-10.8.7.4-3.7 10.4ZM7 19 1.8 13.2l.6-.6L8.8 19ZM16.9 19l4.6-6.6.6.5-3.6 6.1ZM2.5 19h19v2h-19Z',
  'horse': 'M7 22c.2-3 .9-5.3 2.7-7.3-1.4.4-2.6 1.4-3.8 1.6-1.4.2-2.6-.9-2.4-2.3.3-1.6 2.7-4.7 4.6-6.4.4-1.1.4-2.4 1-3.6l1.7 1.6c.7-.3 1.4-.4 2.2-.4 4.6.2 7.6 4.6 7.6 10.6 0 2.1-.3 4.2-.8 6.2Z',
  'weapon': 'M3.4 2.4h-1v1l10.8 11 1.8-1.8ZM19.3 13.6l-1.4-1.4-5.7 5.7 1.4 1.4 1.6-1.6 3.3 3.3 2.5-.1.1-2.5-3.3-3.3ZM20.6 2.4h1v1l-6.4 6.5-1.8-1.8ZM4.7 13.6l1.4-1.4 5.7 5.7-1.4 1.4-1.6-1.6-3.3 3.3-2.5-.1-.1-2.5 3.3-3.3Z',
  'boat': 'M2.5 15h19l-3.6 5.5H6ZM11 2.5v11.3H4.6ZM12.6 4.2c3.3 2.2 5.6 5.6 6.4 9.6h-6.4Z',
  'catapult': 'M2 15h20v2H2ZM6 14l5-9h2l5 9h-3l-3-5-3 5ZM3 3h6a3 3 0 0 1-6 0ZM5 6l2-2 14 9-2 2ZM7 17a2.5 2.5 0 1 1 0 5 2.5 2.5 0 1 1 0-5ZM17 17a2.5 2.5 0 1 1 0 5 2.5 2.5 0 1 1 0-5Z',
  'city': 'M2.5 21.5V9.5h3.2v2.2h1.8V9.5h3V5h1.4V2.5L15 3.6l-2.1 1v.4h.7v4.5h3v2.2h1.8V9.5h3.2v12h-7.5v-3.7a2.1 2.1 0 0 0-4.2 0v3.7Z',
  'stockpile': 'M3.5 10.3C3.5 7 7.3 4.5 12 4.5s8.5 2.5 8.5 5.8v.7h-17Zm0 2.2h17v8h-17Zm7 1.8v3.5h3v-3.5Z',
  'star': 'm12 2.5 2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4l-5.9 3.1 1.2-6.5L2.5 9.4l6.6-.9Z',
  'shield': 'M12 2.5 20 5.5v6c0 5-3.4 8.7-8 10-4.6-1.3-8-5-8-10v-6Z',
  'swords': 'M3.4 2.4h-1v1l10.8 11 1.8-1.8ZM19.3 13.6l-1.4-1.4-5.7 5.7 1.4 1.4 1.6-1.6 3.3 3.3 2.5-.1.1-2.5-3.3-3.3ZM20.6 2.4h1v1l-6.4 6.5-1.8-1.8ZM4.7 13.6l1.4-1.4 5.7 5.7-1.4 1.4-1.6-1.6-3.3 3.3-2.5-.1-.1-2.5 3.3-3.3Z',
  'computer': 'M4 5h16v10H4ZM9 19h6M12 15v4',
  'check': 'm5 12.5 4.5 4.5L19 7.5',
  'bell': 'M12 3a5 5 0 0 0-5 5v4l-2 4h14l-2-4V8a5 5 0 0 0-5-5Zm-2 15a2 2 0 0 0 4 0Z',
  'trade': 'M4 8h13l-3.5-3.5M20 16H7l3.5 3.5',
  'menu': 'M3 5h18v2.4H3ZM3 10.8h18v2.4H3ZM3 16.6h18v2.4H3Z',
  'person': 'M12 3.5a4 4 0 1 1 0 8 4 4 0 0 1 0-8ZM4 21c0-4.4 3.6-7.5 8-7.5s8 3.1 8 7.5Z',
};

/// Icons drawn with strokes instead of fills.
const _stroked = {'computer', 'check', 'trade'};

const goodColors = {'gold': Color(0xfff5c542), 'iron': Color(0xff9fb4c7), 'coal': Color(0xff8a8f9c), 'timber': Color(0xff79b85a), 'horses': Color(0xffc99a62)};

const goodLabels = {'gold': 'Gold', 'iron': 'Iron', 'coal': 'Coal', 'timber': 'Timber', 'horses': 'Horses'};

final _cache = <String, Path>{};

/// The icon as a path in a 24x24 box.
Path iconPath(String name) => _cache.putIfAbsent(name, () => parseSvgPath(_icons[name]!));

bool isStroked(String name) => _stroked.contains(name);

/// A minimal SVG path-data parser: M L H V C S Q T A Z, absolute and relative.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[a-zA-Z]|-?(?:\d*\.\d+|\d+\.?)(?:e-?\d+)?').allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  var cmd = '';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  var cx = 0.0, cy = 0.0; // last control point
  double num() => double.parse(tokens[i++]);
  bool isCmd(String t) => RegExp(r'^[a-zA-Z]$').hasMatch(t);
  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + num();
        y = oy + num();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        cmd = rel ? 'l' : 'L'; // further pairs are line-tos
      case 'L':
        x = ox + num();
        y = oy + num();
        path.lineTo(x, y);
      case 'H':
        x = ox + num();
        path.lineTo(x, y);
      case 'V':
        y = (rel ? y : 0) + num();
        path.lineTo(x, y);
      case 'C':
        final x1 = ox + num(), y1 = oy + num();
        cx = ox + num();
        cy = oy + num();
        x = ox + num();
        y = oy + num();
        path.cubicTo(x1, y1, cx, cy, x, y);
        continue;
      case 'S':
        final x1 = 2 * x - cx, y1 = 2 * y - cy;
        cx = ox + num();
        cy = oy + num();
        x = ox + num();
        y = oy + num();
        path.cubicTo(x1, y1, cx, cy, x, y);
        continue;
      case 'Q':
        cx = ox + num();
        cy = oy + num();
        x = ox + num();
        y = oy + num();
        path.quadraticBezierTo(cx, cy, x, y);
        continue;
      case 'A':
        final rx = num(), ry = num(), rot = num();
        final large = num() != 0, sweep = num() != 0;
        x = ox + num();
        y = oy + num();
        path.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: large, clockwise: sweep);
      case 'Z':
        path.close();
        x = sx;
        y = sy;
      default:
        i++;
    }
    cx = x;
    cy = y;
  }
  return path;
}

/// Paint an icon centered at `center`, `size` wide.
void paintIcon(Canvas canvas, String name, Offset center, double size, Color color) {
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size / 2);
  canvas.scale(size / 24);
  final paint = Paint()..color = color;
  if (isStroked(name)) {
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
  }
  canvas.drawPath(iconPath(name), paint);
  canvas.restore();
}

/// An icon as a widget.
class GameIcon extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  const GameIcon(this.name, {super.key, this.size = 18, this.color = const Color(0xffeff8f6)});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _IconPainter(name, color));
}

class _IconPainter extends CustomPainter {
  final String name;
  final Color color;
  _IconPainter(this.name, this.color);
  @override
  void paint(Canvas canvas, Size size) => paintIcon(canvas, name, size.center(Offset.zero), math.min(size.width, size.height), color);
  @override
  bool shouldRepaint(_IconPainter old) => old.name != name || old.color != color;
}
