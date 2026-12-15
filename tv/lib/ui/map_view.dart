// The map: a board image painted once per change of the game state, with the
// remote's cursor, highlights and short animations drawn on top each frame.
// Geometry is in cell units; the map is fitted to the space it is given.
// Ported from the web version's renderer.ts.

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../engine/map.dart';
import '../engine/rules.dart' show isDoubled;
import '../engine/types.dart';
import 'aim.dart';
import 'geometry.dart';
import 'icons.dart';
import 'perf.dart';
import 'widgets.dart' show white, black, InputMode, arrowOf;

const _neutralFill = Color(0xffd9ccab);
const _neutralDark = Color(0xff7d6c4b);

class Highlight {
  /// Territories that can be chosen right now, lit a little and outlined.
  final Set<int>? selectable;
  final List<int> selected;
  final int? target;
  final (int, int)? arc;
  final List<(int from, int to, Color color)> arrows;

  /// Faded boats showing where a new boat could go.
  final List<(int cell, bool selected)> ghosts;

  /// The outline color of `selected` lands: gold for your own choice, a lord's color for theirs.
  final Color? tint;

  /// Lands a previewed action involves (where a force starts, a stop on its
  /// way): a steady gold outline, no pulse.
  final List<int> marked;

  /// A short label on a land: odds when attacking, defense when hiding a stockpile.
  final Map<int, String> labels;

  /// Lands that changed hands since your last turn, outlined in the new owner's color.
  final List<(int, Color)> changed;
  const Highlight({
    this.selectable,
    this.selected = const [],
    this.target,
    this.arc,
    this.arrows = const [],
    this.ghosts = const [],
    this.tint,
    this.marked = const [],
    this.labels = const {},
    this.changed = const [],
  });
}

/// Where an attack's arrow starts: its force's land, else a land of the attacker's next to the target.
int attackSource(GameState s, int attacker, int target, Force? force) {
  if (force != null) return force.from;
  for (final n in analyze(s.map).territories[target].neighbors) {
    if (s.territories[n].owner == attacker) return n;
  }
  return -1;
}

(Color, Color) ownerColors(int owner, GameState s) {
  if (owner < 0 || owner >= s.players.length) return (_neutralFill, _neutralDark);
  final c = s.players[owner].color;
  return (Color(colors[c].fill), Color(colors[c].dark));
}

Color shade(Color c, double amount) {
  int ch(double x) {
    final v = x * 255;
    return (amount < 0 ? v * (1 + amount) : v + (255 - v) * amount).round().clamp(0, 255);
  }

  return Color.fromARGB(255, ch(c.r), ch(c.g), ch(c.b));
}

// Dotted preview and flight use the same curve. Bend vertical paths
// sideways and turn the arc inward near the top edge of the board.
Offset _flight(Offset a, Offset b, double t) {
  final d = b - a;
  final bend = d.dx.abs() < d.dy.abs() * 0.45 ? Offset(a.dx < 6 ? 1 : -1, -0.3) : Offset(0, a.dy + b.dy < 10 ? 1 : -1);
  return a + d * t + bend * ((1.2 + d.distance * 0.2) * 4 * t * (1 - t));
}

const _gold = Color(0xffffcf62);

class _Anim {
  /// Set on the first frame after it is added: [delay] after that frame.
  double? start;
  final double delay, duration;
  String kind = '';
  final void Function(Canvas c, _View v, double t) draw;
  _Anim(this.delay, this.duration, this.draw);
}

/// Maps cell coordinates to the screen.
class _View {
  final double scale;
  final Offset origin;
  const _View(this.scale, this.origin);
  Offset at(Offset cell) => origin + cell * scale;
}

/// Animations and the victory sweep, driven by the game screen.
/// Whether this screen keeps up with the map moving at 60 frames a second.
/// Some TVs top out near 40, whatever is drawn, and unevenly: there, once
/// most of the first 90 such frames have been late, the map moves at a
/// steady 30 instead, for the rest of the run.
class _Pace {
  static bool half = false, measuring = false;
  static var _seen = 0, _late = 0;
  static var _listening = false;

  static void listen() {
    if (_listening) return;
    _listening = true;
    late final TimingsCallback watch;
    watch = (timings) {
      if (!measuring) return;
      for (final t in timings) {
        _seen++;
        if (t.totalSpan.inMicroseconds > 20000) _late++;
      }
      if (_seen < 90) return;
      half = _late * 2 > _seen;
      if (perfLog) Perf.painted(half ? 'HALF RATE' : 'full rate');
      SchedulerBinding.instance.removeTimingsCallback(watch);
    };
    SchedulerBinding.instance.addTimingsCallback(watch);
  }
}

/// The map's time, in milliseconds: the time of the frame being drawn. It
/// never starts over, and in tests it is their own steady fake time.
double _frameNow() => SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds / 1000;

class MapController extends ChangeNotifier {
  final List<_Anim> _anims = [];
  MapInfo? _info;
  GameState? _state;

  /// During the victory sweep: lands shown as the winner's, as if conquered.
  List<int>? shownOwner;
  _Sweep? _sweep;

  Offset _center(int t) {
    final info = _info!;
    final (x, y) = cellXY(info.data, info.territories[t].anchor);
    return Offset(x + 0.5, y + 0.5);
  }

  String _kind = '';
  void _add(double duration, void Function(Canvas, _View, double) draw, [double delay = 0]) {
    _anims.add(_Anim(delay, duration, draw)..kind = _kind);
    notifyListeners();
  }

  void ripple(int t, Color color, [double delay = 0]) {
    final c = _center(t);
    _kind = 'ripple';
    _add(700, (canvas, v, p) {
      canvas.drawCircle(
        v.at(c),
        (0.4 + p * 2.2) * v.scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.18 * v.scale
          ..color = color.withValues(alpha: 1 - p),
      );
    }, delay);
  }

  void floatLabel(int t, String text, Color color, String icon, [double delay = 0]) {
    final c = _center(t);
    _kind = 'label';
    _add(1300, (canvas, v, p) {
      final e = 1 - math.pow(1 - p, 2);
      final alpha = p < 0.75 ? 1.0 : 1 - (p - 0.75) / 0.25;
      final s = v.scale;
      final pos = v.at(c) + Offset(0, (-0.4 - e * 1.6) * s);
      final w = math.max(2.1 * s, 44.0), h = math.max(0.96 * s, 20.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: pos, width: w, height: h), Radius.circular(h / 2)),
        Paint()..color = const Color(0xd1081820).withValues(alpha: 0.82 * alpha),
      );
      paintIcon(canvas, icon, pos + Offset(-w / 2 + h * 0.5, 0), h * 0.75, color.withValues(alpha: alpha));
      _text(canvas, text, pos + Offset(h * 0.3, 0), h * 0.62, white.withValues(alpha: alpha));
    }, delay);
  }

  void arrow(int from, int to, Color color, double delay, double duration) {
    _kind = 'arrow';
    _add(duration, (canvas, v, p) {
      final e = 1 - math.pow(1 - math.min(1.0, p * 1.4), 3);
      final alpha = p > 0.85 ? (1 - p) / 0.15 : 1.0;
      _drawArrow(canvas, v, _center(from), _center(to), color.withValues(alpha: alpha), math.max(0.05, e.toDouble()));
    }, delay);
  }

  void _lob(int from, int to, Color color, double delay) {
    final a = _center(from), b = _center(to);
    _kind = 'catapult';
    _add(780, (canvas, v, t) {
      final r = math.max(3.5, v.scale * (0.33 + t * (1 - t) * 0.6));
      final pen = Paint();
      final ground = v.at(a + (b - a) * t);
      canvas.drawOval(Rect.fromCenter(center: ground, width: r * 2, height: r), pen..color = const Color(0x62000000));
      for (var i = 7; i > 0; i--) {
        final q = t - i * 0.023;
        if (q < 0) continue;
        final k = 1 - i / 8;
        canvas.drawCircle(v.at(_flight(a, b, q)), r * k, pen..color = Color.lerp(color, _gold, k)!.withValues(alpha: k));
      }
      final at = v.at(_flight(a, b, t));
      canvas.drawCircle(at, r * 1.28, pen..color = _gold);
      canvas.drawCircle(at, r, pen..color = const Color(0xff24313a));
      canvas.drawCircle(at - Offset(r * .28, r * .32), r * .46, pen..color = const Color(0xffa2bac0));
    }, delay);
    _add(420, (canvas, v, t) {
      final at = v.at(b);
      final pen = Paint()
        ..color = _gold.withValues(alpha: 1 - t)
        ..strokeWidth = math.max(1.5, v.scale * .22)
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 10; i++) {
        final ray = Offset.fromDirection(i * math.pi / 5, v.scale * (i.isEven ? 2 : 1.4));
        canvas.drawLine(at + ray * t, at + ray * (0.45 + t * 0.55), pen);
      }
    }, delay + 780);
  }

  void burst(int t, Color color, String label, double delay) {
    final c = _center(t);
    _kind = 'burst';
    _add(1600, (canvas, v, p) {
      final s = v.scale;
      for (final k in const [0.0, 0.15]) {
        final q = math.max(0.0, p - k);
        canvas.drawCircle(
          v.at(c),
          (0.5 + q * 4) * s,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.3 * (1 - p) * s, 0.1)
            ..color = color.withValues(alpha: math.max(0, 1 - p * 1.3)),
        );
      }
      final alpha = p < 0.8 ? 1.0 : (1 - p) / 0.2;
      final pos = v.at(c) + Offset(0, (-1.2 - math.min(1, p * 3) * 0.6) * s);
      _text(
        canvas,
        label,
        pos,
        math.max(0.9 * s, 18),
        (label == 'Repelled!' ? const Color(0xffffd7d7) : const Color(0xfffff6d8)).withValues(alpha: alpha),
        outline: true,
      );
    }, delay);
  }

  int _attackSource(int attacker, int target, Force? force) => attackSource(_state!, attacker, target, force);

  void animateEvents(List<LoggedEvent> events, GameState s) {
    _state = s;
    _info = analyze(s.map);
    var delay = 0.0;
    for (final le in events) {
      final e = le.event;
      // The harvest is shown land by land by the game screen.
      if (harvestGood(e) != null) continue;
      switch (e.kind) {
        case 'pick':
        case 'stockpile':
          ripple(e.i('territory'), ownerColors(e.i('player'), s).$1, delay);
        case 'catapult':
          if (e['territory'] case final int t) ripple(t, _gold, delay);
        case 'build':
          ripple(e.i('territory'), const Color(0xfffff4c8), delay);
        case 'ship':
          final m = e.move!;
          if (m.kind != 'stockpile') {
            arrow(m.from, m.to, const Color(0xffffe7a8), delay, 900);
          } else {
            ripple(m.to, const Color(0xfff5c542), delay);
          }
        case 'shot':
          final color = ownerColors(e.i('player'), s).$1;
          _lob(e.i('from'), e.i('target'), color, delay);
          burst(e.i('target'), _gold, '${e.s('item')} lost', delay + 780);
          delay += 1100;
        case 'battle':
          final from = _attackSource(e.i('attacker'), e.i('target'), e.force);
          final color = ownerColors(e.i('attacker'), s).$1;
          if (from >= 0) arrow(from, e.i('target'), color, delay, 650);
          burst(e.i('target'), e.b('won') ? color : white, e.b('won') ? 'Conquered!' : 'Repelled!', delay + 550);
          delay += 900;
      }
    }
  }

  /// Every land turns to the winner, one after another, spreading outward from their realm.
  /// Turns every land to the winner's color, ring by ring, one ring to a beat
  /// of the Prelude in C that plays under it. Returns how long that takes (ms).
  double celebrate(GameState s, int winner) {
    if (winner < 0) return 0;
    const ring = 833.0, stagger = 90.0;
    _state = s;
    _info = analyze(s.map);
    final delays = List<double>.filled(s.territories.length, -1);
    var frontier = [
      for (var i = 0; i < s.territories.length; i++)
        if (s.territories[i].owner == winner) i,
    ];
    for (final i in frontier) {
      delays[i] = 0;
    }
    var step = 0;
    while (frontier.isNotEmpty) {
      step++;
      final next = <int>[];
      for (final f in frontier) {
        for (final n in _info!.territories[f].neighbors) {
          if (delays[n] >= 0) continue;
          // A little stagger within each ring, so lands fall one by one.
          delays[n] = step * ring + next.length * stagger;
          next.add(n);
        }
      }
      frontier = next;
    }
    // Islands unreachable over land fall last.
    for (var i = 0; i < delays.length; i++) {
      if (delays[i] < 0) delays[i] = (step + 1) * ring + i * stagger;
    }
    shownOwner = [for (final t in s.territories) t.owner];
    _sweep = _Sweep(winner, ownerColors(winner, s).$1, delays);
    notifyListeners();
    return delays.fold(0.0, math.max);
  }

  void clearSweep() {
    shownOwner = null;
    _sweep = null;
  }

  /// Advance the clock; returns true while anything is still moving.
  bool _tick(double now, VoidCallback boardChanged) {
    for (final a in _anims) {
      a.start ??= now + a.delay;
    }
    _anims.removeWhere((a) => now > a.start! + a.duration);
    final sw = _sweep;
    var sweeping = false;
    if (sw != null && shownOwner != null) {
      var changed = false;
      for (var i = 0; i < sw.delays.length; i++) {
        if (shownOwner![i] == sw.winner) continue;
        if (now - (sw.start ??= now) >= sw.delays[i]) {
          shownOwner![i] = sw.winner;
          changed = true;
          ripple(i, sw.color);
        } else {
          sweeping = true;
        }
      }
      if (changed) boardChanged();
      if (!sweeping) _sweep = null;
    }
    return _anims.isNotEmpty || sweeping;
  }
}

class _Sweep {
  final int winner;
  final Color color;
  final List<double> delays;
  double? start;
  _Sweep(this.winner, this.color, this.delays);
}

void _text(Canvas canvas, String text, Offset center, double size, Color color, {bool outline = false}) {
  TextPainter tp(Paint? fg) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: 'Roboto', fontSize: size, fontWeight: FontWeight.w800, color: fg == null ? color : null, foreground: fg),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  if (outline) {
    final o = tp(
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.22
        ..color = const Color(0xe606121a).withValues(alpha: 0.9 * color.a),
    );
    o.paint(canvas, center - Offset(o.width / 2, o.height / 2));
    o.dispose();
  }
  final t = tp(null);
  t.paint(canvas, center - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

void _drawArrow(Canvas canvas, _View v, Offset a0, Offset b0, Color color, double progress) {
  final a = v.at(a0), b = v.at(b0);
  final s = v.scale;
  final d = b - a;
  final len = d.distance == 0 ? 1.0 : d.distance;
  final u = d / len;
  final end = a + d * progress - u * 0.5 * s;
  // Gentle arc.
  final m = (a + end) / 2 + Offset(-u.dy, u.dx) * len * 0.15;
  final path = Path()
    ..moveTo(a.dx, a.dy)
    ..quadraticBezierTo(m.dx, m.dy, end.dx, end.dy);
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.42 * s
      ..color = black.withValues(alpha: 0.35 * color.a),
  );
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.26 * s
      ..color = color,
  );
  // Head, aligned with the curve's end tangent.
  final t = end - m;
  final h = t / (t.distance == 0 ? 1 : t.distance);
  final head = Path()
    ..moveTo(end.dx + h.dx * 0.55 * s, end.dy + h.dy * 0.55 * s)
    ..lineTo(end.dx + (-h.dy * 0.45 - h.dx * 0.2) * s, end.dy + (h.dx * 0.45 - h.dy * 0.2) * s)
    ..lineTo(end.dx + (h.dy * 0.45 - h.dx * 0.2) * s, end.dy + (-h.dx * 0.45 - h.dy * 0.2) * s)
    ..close();
  canvas.drawPath(head, Paint()..color = color);
}

/// The goods of a harvest, in the order each lord's are shown.
const harvestOrder = ['gold', 'iron', 'coal', 'timber', 'horses'];

/// How long each land's harvest is shown.
const harvestStepMs = 900.0;

/// The good an event harvests, if it is part of a harvest.
String? harvestGood(GameEvent e) => switch (e.kind) {
  'produce' => e.s('good'),
  'horse' => 'horses',
  _ => null,
};

/// The harvest in these events, one land at a time: lord by lord in turn
/// [order], each lord's goods in [harvestOrder].
List<GameEvent> harvestSteps(List<LoggedEvent> events, List<int> order) {
  final steps = [
    for (final le in events)
      if (harvestGood(le.event) != null) le.event,
  ];
  int lord(GameEvent e) {
    final i = order.indexOf(e.i('player'));
    return i < 0 ? order.length + e.i('player') : i;
  }

  steps.sort((a, b) {
    final byLord = lord(a).compareTo(lord(b));
    if (byLord != 0) return byLord;
    final byGood = harvestOrder.indexOf(harvestGood(a)!).compareTo(harvestOrder.indexOf(harvestGood(b)!));
    return byGood != 0 ? byGood : a.i('territory').compareTo(b.i('territory'));
  });
  return steps;
}

/// Works out a map's crosshair stops on another isolate (top level, so the
/// closure sent there holds only the map).
Future<Aim> _fewestStops(MapData map) => kIsWeb ? Future(() => Aim.fewest(map)) : Isolate.run(() => Aim.fewest(map));

/// The map, with a cursor moved by the remote's arrows.
class MapView extends StatefulWidget {
  final GameState state;
  final Highlight highlight;
  final MapController? controller;

  /// The cursor's territory, or -1 for none. Moving it calls `onCursor`.
  final int cursor;
  final ValueChanged<int>? onCursor;

  /// OK pressed on the map.
  final ValueChanged<int>? onPick;
  final FocusNode? focusNode;
  final bool interactive;

  /// While choosing a land: a mouse's hover moves the cursor (it points, a
  /// click chooses), as the remote's arrows do.
  final bool hoverPoints;

  /// For a reversible selection, one tap can open the panel immediately.
  final bool pickOnTap;

  const MapView({
    super.key,
    required this.state,
    this.highlight = const Highlight(),
    this.controller,
    this.cursor = -1,
    this.onCursor,
    this.onPick,
    this.focusNode,
    this.interactive = true,
    this.hoverPoints = false,
    this.pickOnTap = false,
  });
  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = ValueNotifier<double>(0);
  MapData? _map;
  MapInfo? _info;
  List<Shape> _shapes = [];
  Path? _land, _coast;
  ui.Image? _board;
  String _boardKey = '';
  Size _size = Size.zero;
  double _dpr = 1;

  /// Read from the node itself, never kept as a copy.
  bool get _focused => widget.focusNode?.hasPrimaryFocus ?? _ownFocus;
  bool _ownFocus = false;

  /// The land under the mouse pointer, or -1.
  int _hover = -1;

  /// The crosshair, in cells, always on a square's center.
  Offset? _aimAt;

  /// The crosshair's stops for the map: one square per press until they are
  /// worked out, away from the frame being drawn.
  Aim? _aim;
  MapData? _aimMap;
  Aim _stops() {
    final map = widget.state.map;
    if (!identical(map, _aimMap)) {
      _aimMap = map;
      _aim = Aim.all(map);
      _fewestStops(map).then((aim) {
        if (identical(map, _aimMap)) _aim = aim;
      });
    }
    return _aim!;
  }

  int _landAtCell(Offset c) {
    final map = widget.state.map;
    final x = c.dx.floor(), y = c.dy.floor();
    if (x < 0 || y < 0 || x >= map.width || y >= map.height) return -1;
    return map.cells[y * map.width + x];
  }

  /// Keeps the crosshair on the cursor's land when the game moves the cursor.
  void _syncAim() {
    final c = widget.cursor;
    if (c < 0) {
      _aimAt ??= Offset((widget.state.map.width ~/ 2) + 0.5, (widget.state.map.height ~/ 2) + 0.5);
      return;
    }
    if (_aimAt == null || _landAtCell(_aimAt!) != c) _aimAt = _centerOf(c);
  }

  void _modeChanged() {
    _resetZoom();
    setState(_wake);
  }

  int _boardVersion = 0;

  @override
  void initState() {
    super.initState();
    InputMode.keyboard.addListener(_modeChanged);
    _Pace.listen();
    // Every frame while something moves; then only the slow glow, a few
    // times a second (see [_glow]).
    _ticker = createTicker((_) {
      _Pace.measuring = true;
      final now = _frameNow();
      final moving = widget.controller?._tick(now, () => setState(() => _boardVersion++)) ?? false;
      _clock.value = now;
      if (!moving) {
        _Pace.measuring = false;
        _ticker.stop();
        _glow();
      } else if (_Pace.half) {
        // Each frame asked for is drawn, changed or not: ask for every other one.
        _ticker.stop();
        _paceTimer?.cancel();
        _paceTimer = Timer(const Duration(milliseconds: 20), _wake);
      }
    });
    widget.controller?.addListener(_wake);
    _ticker.start();
  }

  bool get _pulsing {
    final h = widget.highlight;
    return _focused || h.selected.isNotEmpty || h.target != null || h.arrows.isNotEmpty || h.ghosts.isNotEmpty || h.changed.isNotEmpty;
  }

  Timer? _paceTimer;

  void _wake() {
    if (!_ticker.isActive) _ticker.start();
  }

  /// The pulse of the cursor and the chosen lands is slow: 25 redraws a
  /// second are plenty, and leave the screen alone in between.
  Timer? _glowTimer;
  void _glow() {
    _glowTimer?.cancel();
    _glowTimer = null;
    if (!mounted || !_pulsing) return;
    _glowTimer = Timer.periodic(const Duration(milliseconds: 40), (t) {
      if (!mounted || !_pulsing || _ticker.isActive) {
        t.cancel();
        if (identical(_glowTimer, t)) _glowTimer = null;
        return;
      }
      _clock.value++;
    });
  }

  @override
  void didUpdateWidget(MapView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_wake);
      widget.controller?.addListener(_wake);
    }
    _wake();
  }

  @override
  void dispose() {
    InputMode.keyboard.removeListener(_modeChanged);
    widget.controller?.removeListener(_wake);
    _glowTimer?.cancel();
    _paceTimer?.cancel();
    _zoom.dispose();
    _ticker.dispose();
    _board?.dispose();
    _base?.dispose();
    super.dispose();
  }

  void _ensureShapes() {
    final map = widget.state.map;
    if (identical(map, _map)) return;
    _map = map;
    _info = analyze(map);
    _shapes = [for (final t in _info!.territories) territoryShape(map, t.id, 0.07)];
    _land = landPath(map, 0.12);
    _coast = landPath(map, 0.4);
    _boardKey = '';
  }

  _View _view(Size size) {
    final map = widget.state.map;
    final scale = math.min(size.width / map.width, size.height / map.height);
    final origin = Offset((size.width - map.width * scale) / 2, (size.height - map.height * scale) / 2);
    return _View(scale, origin);
  }

  void _ensureBoard() {
    final s = widget.state;
    final key = '${s.version}:${s.settings.seed}:$_size:$_dpr:$_boardVersion:${identityHashCode(s)}';
    if (key == _boardKey && _board != null) return;
    _boardKey = key;
    final v = _view(_size);
    final k = v.scale * _dpr;
    final w = (s.map.width * k).ceil(), h = (s.map.height * k).ceil();
    if (w <= 0 || h <= 0) return;
    // The water, coast and land shadows (blurred, the costly part) only
    // change with the map: drawn once, under the lands after every move.
    final baseKey = '${s.settings.seed}:${identityHashCode(s.map)}:$_size:$_dpr';
    if (baseKey != _baseKey || _base == null) {
      _baseKey = baseKey;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec)..scale(k);
      _paintBase(canvas);
      final pic = rec.endRecording();
      _base?.dispose();
      _base = pic.toImageSync(w, h);
      pic.dispose();
    }
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawImage(_base!, Offset.zero, Paint());
    canvas.scale(k);
    _paintBoard(canvas, k);
    final pic = rec.endRecording();
    _board?.dispose();
    _board = pic.toImageSync(w, h);
    pic.dispose();
  }

  ui.Image? _base;
  String _baseKey = '';

  // -------------------------------------------------------------------------
  // The cached board, in cell units

  /// What never changes during a game: the sea, its waves, the coast's glow
  /// and the lands' shadows.
  void _paintBase(Canvas canvas) {
    final map = widget.state.map;
    final full = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, map.width.toDouble(), map.height.toDouble()), const Radius.circular(0.9));
    canvas.drawRRect(full, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, map.height.toDouble()), const [Color(0xff123a49), Color(0xff0a2230)]));
    canvas.save();
    canvas.clipRRect(full);
    // Chart lines belong to the cached sea, never to the animation pass.
    final grid = Path();
    for (double x = 2; x < map.width; x += 4) {
      grid
        ..moveTo(x, 0)
        ..lineTo(x, map.height.toDouble());
    }
    for (double y = 2; y < map.height; y += 4) {
      grid
        ..moveTo(0, y)
        ..lineTo(map.width.toDouble(), y);
    }
    canvas.drawPath(
      grid,
      Paint()
        ..color = const Color(0x0ea0dceb)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .045,
    );
    // Little wave marks, seeded by position so they never jump around.
    final wave = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.06
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x2ca0dceb);
    final waves = Path();
    for (var c = 0; c < map.cells.length; c++) {
      if (map.cells[c] != -1) continue;
      final hash = ((c * 2654435761) & 0xFFFFFFFF) / 4294967296;
      if (hash > 0.22) continue;
      final (x, y) = cellXY(map, c);
      final ox = x + 0.2 + hash * 2.4;
      final oy = y + 0.5 + ((hash * 7) % 1) * 0.3;
      waves
        ..moveTo(ox, oy)
        ..quadraticBezierTo(ox + 0.15, oy - 0.15, ox + 0.3, oy)
        ..quadraticBezierTo(ox + 0.45, oy + 0.15, ox + 0.6, oy);
    }
    canvas.drawPath(waves, wave);
    // Shallow water glow along the coast.
    canvas.drawPath(_coast!, Paint()..color = const Color(0x275fc8d7));
    canvas.drawPath(_land!, Paint()..color = const Color(0x1f78d7e1));
    canvas.restore();

    // Land shadow, then territories.
    final shadow = Paint()
      ..color = const Color(0x8c000a10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.18);
    canvas.save();
    canvas.translate(0, 0.12);
    for (final shape in _shapes) {
      canvas.drawPath(shape.path, shadow);
    }
    canvas.restore();
  }

  /// The lands, over [_paintBase]: their owners, pieces and boats.
  void _paintBoard(Canvas canvas, double k) {
    final s = widget.state;
    final map = s.map;
    final info = _info!;
    final shown = widget.controller?.shownOwner;
    for (var id = 0; id < _shapes.length; id++) {
      _paintTerritory(canvas, id, _shapes[id], shown?[id] ?? s.territories[id].owner);
    }

    // Boats sit in coastal water cells next to their territory.
    for (var id = 0; id < s.territories.length; id++) {
      final t = s.territories[id];
      final used = <int, int>{};
      for (final sea in t.boats) {
        final i = used[sea] ?? 0;
        used[sea] = i + 1;
        final berths = info.territories[id].coast[sea];
        if (berths == null || i >= berths.length) continue;
        final (x, y) = cellXY(map, berths[i]);
        _paintToken(canvas, Offset(x + 0.5, y + 0.5), 'boat', ownerColors(shown?[id] ?? t.owner, s), 0.44, true);
      }
    }
  }

  void _paintTerritory(Canvas canvas, int id, Shape shape, int owner) {
    final s = widget.state;
    final t = s.territories[id];
    final (fill, dark) = ownerColors(owner, s);
    final b = shape.bounds;
    canvas.drawPath(shape.path, Paint()..shader = ui.Gradient.linear(Offset(0, b.top), Offset(0, b.bottom), [shade(fill, 0.18), shade(fill, -0.08)]));

    canvas.save();
    canvas.clipPath(shape.path);
    // Soft inner rim: light at the top, darker at the bottom.
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.32;
    canvas.translate(0, 0.08);
    canvas.drawPath(shape.path, rim..color = const Color(0x29ffffff));
    canvas.translate(0, -0.16);
    canvas.drawPath(shape.path, rim..color = const Color(0x1f000000));
    canvas.translate(0, 0.08);
    if (t.city) {
      // Cities are striped, as in the original.
      final stripes = Path();
      for (var d = b.left + b.top - 1; d < b.right + b.bottom + 1; d += 0.55) {
        stripes
          ..moveTo(d - b.top + 1, b.top - 1)
          ..lineTo(d - b.bottom - 1, b.bottom + 1);
      }
      canvas.drawPath(
        stripes,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.16
          ..color = const Color(0x38ffffff),
      );
    }
    canvas.restore();
    canvas.drawPath(
      shape.path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.1
        ..color = dark,
    );

    // Icons: stockpile, weapon, horse, then the resource site.
    final items = <(String, bool)>[
      if (t.owner >= 0 && s.players[t.owner].stockpile == id) ('stockpile', true),
      if (t.catapult) ('catapult', true),
      if (t.weapon) ('weapon', true),
      if (t.horse) ('horse', true),
      if (t.site != null) (t.site!, false),
    ];
    final slots = _slotsFor(id, items.length);
    for (var i = 0; i < items.length && i < slots.length; i++) {
      final (x, y) = cellXY(s.map, slots[i]);
      final (kind, token) = items[i];
      if (token) {
        _paintToken(canvas, Offset(x + 0.5, y + 0.5), kind, (fill, dark), 0.43, false);
      } else if (isDoubled(s, id)) {
        // A city doubles this site: show two, stacked like a pile.
        _paintSite(canvas, Offset(x + 0.3, y + 0.62), kind, dark, 0.66);
        _paintSite(canvas, Offset(x + 0.7, y + 0.38), kind, dark, 0.66);
      } else {
        _paintSite(canvas, Offset(x + 0.5, y + 0.5), kind, dark, 0.78);
      }
    }
  }

  final _slotsCache = <String, List<int>>{};

  /// Spread icons over a territory's interior cells.
  List<int> _slotsFor(int id, int n) {
    final key = '${identityHashCode(_map)}:$id:$n';
    return _slotsCache.putIfAbsent(key, () {
      final map = _map!;
      final ranked = _info!.territories[id].slots;
      final chosen = <int>[];
      for (final minGap in const [2, 1]) {
        for (final c in ranked) {
          if (chosen.length >= n) break;
          if (chosen.contains(c)) continue;
          final (x, y) = cellXY(map, c);
          if (chosen.every((o) {
            final (ox, oy) = cellXY(map, o);
            return math.max((ox - x).abs(), (oy - y).abs()) >= minGap;
          })) {
            chosen.add(c);
          }
        }
      }
      for (final c in ranked) {
        if (chosen.length < n && !chosen.contains(c)) chosen.add(c);
      }
      return chosen;
    });
  }

  void _paintSite(Canvas canvas, Offset at, String site, Color dark, double size) {
    // Engraved look: a light edge below, ink on top.
    paintIcon(canvas, site, at + Offset(0, 1.2 * size / 24), size, const Color(0x59ffffff));
    paintIcon(canvas, site, at, size, shade(dark, -0.25).withValues(alpha: 0.78));
  }

  void _paintToken(Canvas canvas, Offset at, String kind, (Color, Color) colors, double r, bool floating) {
    final special = kind == 'stockpile';
    canvas.drawCircle(
      at + const Offset(0, 0.05),
      r,
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.08),
    );
    canvas.drawCircle(at, r, Paint()..color = floating ? shade(colors.$1, 0.55) : (special ? const Color(0xfffff3cf) : const Color(0xfffbf6ea)));
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = special ? 0.09 : 0.065
        ..color = special ? const Color(0xffc28d14) : colors.$2,
    );
    paintIcon(canvas, kind, at, r * 1.42, special ? const Color(0xff9a6a07) : colors.$2);
  }

  // -------------------------------------------------------------------------
  // Transform the cached board together with its hit targets. Keep remote
  // navigation at full extent so the cursor can never leave the viewport.
  final _zoom = TransformationController();
  void _resetZoom() {
    if (!_zoom.value.isIdentity()) _zoom.value = Matrix4.identity();
  }

  // Remote input

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    _ensureShapes();
    final k = arrowOf(e.logicalKey);
    final dirs = {
      LogicalKeyboardKey.arrowUp: const Offset(0, -1),
      LogicalKeyboardKey.arrowDown: const Offset(0, 1),
      LogicalKeyboardKey.arrowLeft: const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight: const Offset(1, 0),
    };
    final dir = dirs[k];
    if (dir != null) {
      final map = widget.state.map;
      final from = _aimAt ?? Offset(map.width / 2, map.height / 2);
      final (x, y) = _stops().step(from.dx.floor().clamp(0, map.width - 1), from.dy.floor().clamp(0, map.height - 1), dir.dx.toInt(), dir.dy.toInt());
      setState(() => _aimAt = Offset(x + 0.5, y + 0.5));
      _wake();
      final t = _landAtCell(_aimAt!);
      if (t != widget.cursor) widget.onCursor?.call(t);
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent && _isActivate(k) && widget.onPick != null) {
      final t = _aimAt == null ? widget.cursor : _landAtCell(_aimAt!);
      if (t >= 0) widget.onPick!(t);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _isActivate(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.space ||
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  int _territoryAt(Offset local) {
    final v = _view(_size);
    final p = (local - v.origin) / v.scale;
    final map = widget.state.map;
    final x = p.dx.floor(), y = p.dy.floor();
    if (x < 0 || y < 0 || x >= map.width || y >= map.height) return -1;
    return map.cells[y * map.width + x];
  }

  @override
  Widget build(BuildContext context) {
    _ensureShapes();
    _syncAim();
    _stops();
    _dpr = MediaQuery.devicePixelRatioOf(context);
    final painter = LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (size != _size) _size = size;
        _ensureBoard();
        return GestureDetector(
          // Touch and mouse work too (e.g. in an emulator): tap to point, tap again to choose.
          onTapUp: widget.interactive
              ? (d) {
                  final t = _territoryAt(d.localPosition);
                  // Clicking the water lets go of the selected land.
                  if (t < 0) {
                    if (widget.cursor >= 0) widget.onCursor?.call(-1);
                    return;
                  }
                  widget.focusNode?.requestFocus();
                  if (t == widget.cursor || (widget.pickOnTap && (widget.highlight.selectable?.contains(t) ?? false))) {
                    widget.onPick?.call(t);
                  } else {
                    widget.onCursor?.call(t);
                  }
                }
              : null,
          // With a mouse, the land under the pointer gets a faint highlight;
          // only a click moves the cursor, which then stays where it was clicked.
          child: MouseRegion(
            onHover: widget.interactive
                ? (e) {
                    if (!InputMode.hover.value) return;
                    final t = _territoryAt(e.localPosition);
                    if (t != _hover) setState(() => _hover = t);
                    // Over a land (not the water), in pointer mode: point at it.
                    if (widget.hoverPoints && !InputMode.keyboard.value && t >= 0 && t != widget.cursor) widget.onCursor?.call(t);
                  }
                : null,
            onExit: (_) {
              if (_hover >= 0) setState(() => _hover = -1);
            },
            // Its own layer: redrawing the map leaves the panel alone, and the other way round.
            child: RepaintBoundary(
              child: CustomPaint(size: size, painter: _MapPainter(this, _clock)),
            ),
          ),
        );
      },
    );
    if (!widget.interactive) return painter;
    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: _onKey,
      onFocusChange: (f) {
        setState(() => _ownFocus = f);
        _wake();
      },
      child: InputMode.keyboard.value
          ? painter
          : Stack(
              fit: StackFit.expand,
              children: [
                InteractiveViewer(transformationController: _zoom, maxScale: 3, child: painter),
                Positioned(
                  right: 4,
                  bottom: 4,
                  // Transform updates rebuild only this control, never the board.
                  child: ValueListenableBuilder<Matrix4>(
                    valueListenable: _zoom,
                    builder: (context, matrix, button) => matrix.getMaxScaleOnAxis() > 1.01 ? button! : const SizedBox.shrink(),
                    child: Semantics(
                      button: true,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _resetZoom,
                          child: Container(
                            alignment: Alignment.center,
                            height: 44,
                            width: 82,
                            decoration: BoxDecoration(
                              color: const Color(0xf0091d27),
                              border: Border.all(color: const Color(0x80ffffff)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Fit map',
                              style: TextStyle(color: white, fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _MapPainter extends CustomPainter {
  final _MapViewState st;
  final ValueNotifier<double> clock;
  _MapPainter(this.st, this.clock) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    if (perfLog) {
      final h = st.widget.highlight;
      Perf.painted('mapPainter');
      final now = _frameNow();
      for (final k in {
        for (final a in st.widget.controller?._anims ?? <_Anim>[])
          if (a.start != null && now >= a.start!) a.kind,
      }) {
        Perf.painted('~$k');
      }
      for (final (name, on) in [
        ('arrows', h.arrows.isNotEmpty),
        ('target', h.target != null),
        ('selected', h.selected.isNotEmpty),
        ('changed', h.changed.isNotEmpty),
        ('ghosts', h.ghosts.isNotEmpty),
        ('selectable', h.selectable != null),
      ]) {
        if (on) Perf.painted(name);
      }
    }
    final board = st._board;
    if (board == null) return;
    final w = st.widget;
    final v = st._view(size);
    final map = w.state.map;
    final dst = Rect.fromLTWH(v.origin.dx, v.origin.dy, map.width * v.scale, map.height * v.scale);
    // The cached image already matches physical pixels. Zoom magnifies it,
    // so bilinear filtering is sufficient without building mipmaps.
    canvas.drawImageRect(board, Rect.fromLTWH(0, 0, board.width.toDouble(), board.height.toDouble()), dst, Paint()..filterQuality = FilterQuality.low);
    final now = _frameNow();
    final pulse = 0.5 + 0.5 * math.sin(now / 260);

    canvas.save();
    canvas.translate(v.origin.dx, v.origin.dy);
    canvas.scale(v.scale);
    final lw = 1 / v.scale;
    final h = w.highlight;
    final shapes = st._shapes;
    if (h.selectable != null) {
      // The lands you can choose are lit a little; the rest keep their colors.
      final lit = Paint()..color = const Color(0x1affffff);
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lw * 1.5
        ..color = const Color(0x8cffffff);
      for (final id in h.selectable!) {
        if (id >= shapes.length) continue;
        canvas.drawPath(shapes[id].path, lit);
        canvas.drawPath(shapes[id].path, edge);
      }
    }
    for (final (id, color) in h.changed) {
      if (id < 0 || id >= shapes.length) continue;
      canvas.drawPath(shapes[id].path, Paint()..color = color.withValues(alpha: 0.18 + 0.14 * pulse));
      canvas.drawPath(
        shapes[id].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * 3
          ..color = Color.lerp(color, white, 0.35)!.withValues(alpha: 0.7 + 0.3 * pulse),
      );
    }
    for (final id in h.marked) {
      if (id < 0 || id >= shapes.length) continue;
      canvas.drawPath(shapes[id].path, Paint()..color = const Color(0x24fff0c8));
      canvas.drawPath(
        shapes[id].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * 3
          ..color = const Color(0xd9ffe7a8),
      );
    }
    for (final id in h.selected) {
      if (id < 0 || id >= shapes.length) continue;
      final tint = h.tint ?? const Color(0xffffe7a8);
      canvas.drawPath(shapes[id].path, Paint()..color = (h.tint ?? const Color(0xfffff0c8)).withValues(alpha: 0.14 + 0.1 * pulse));
      canvas.drawPath(
        shapes[id].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * (3 + pulse * 2)
          ..color = tint.withValues(alpha: 0.55 + 0.45 * pulse),
      );
    }
    final target = h.target;
    if (target != null && target >= 0 && target < shapes.length) {
      canvas.drawPath(shapes[target].path, Paint()..color = Color.fromRGBO(255, 70, 70, 0.12 + 0.12 * pulse));
      canvas.drawPath(
        shapes[target].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * (3 + pulse * 3)
          ..color = Color.fromRGBO(255, 90, 90, 0.6 + 0.4 * pulse),
      );
    }
    for (final (cell, selected) in h.ghosts) {
      final (x, y) = cellXY(map, cell);
      final c = Offset(x + 0.5, y + 0.5);
      if (selected) {
        canvas.drawCircle(
          c,
          0.62 + pulse * 0.12,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = lw * 3
            ..color = Color.fromRGBO(255, 231, 168, 0.6 + 0.4 * pulse),
        );
      }
      canvas.drawCircle(c, 0.46, Paint()..color = white.withValues(alpha: selected ? 0.9 : 0.45));
      paintIcon(canvas, 'boat', c, 0.62, const Color(0xff10303c).withValues(alpha: selected ? 1 : 0.6));
    }
    // Under a mouse, the land the pointer is over: a light wash and a faint edge.
    final cur = w.cursor;
    final mouse = !InputMode.keyboard.value && w.interactive;
    final hover = st._hover;
    if (mouse && hover >= 0 && hover < shapes.length && hover != cur) {
      canvas.drawPath(shapes[hover].path, Paint()..color = white.withValues(alpha: 0.08));
      canvas.drawPath(
        shapes[hover].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * 1.6
          ..color = white.withValues(alpha: 0.45),
      );
    }
    // The cursor: a bright, breathing outline, while the map has the remote's
    // focus or once a land has been clicked.
    if (cur >= 0 && cur < shapes.length && (st._focused || mouse)) {
      canvas.drawPath(
        shapes[cur].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * (7 + pulse * 3)
          ..color = black.withValues(alpha: 0.35),
      );
      canvas.drawPath(
        shapes[cur].path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * (3.5 + pulse * 2)
          ..color = white.withValues(alpha: 0.75 + 0.25 * pulse),
      );
    }
    final aim = st._aimAt;
    if (aim != null && st._focused && InputMode.keyboard.value) {
      // The crosshair: a ring and four ticks, dark under light so it shows on any color.
      for (final (width, color) in [(lw * 6, black.withValues(alpha: 0.55)), (lw * 2.6, white)]) {
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = color;
        canvas.drawCircle(aim, 0.75, pen);
        for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
          canvas.drawLine(aim + d * 0.45, aim + d * 1.25, pen);
        }
      }
      canvas.drawCircle(aim, 0.09, Paint()..color = white);
    }
    canvas.restore();

    for (final (from, to, color) in h.arrows) {
      _drawArrow(canvas, v, st._centerOf(from), st._centerOf(to), color.withValues(alpha: 0.75 + 0.25 * pulse), 1);
    }
    if (h.arc case (final from, final to)) {
      final a = st._centerOf(from), b = st._centerOf(to);
      final pen = Paint();
      final r = math.max(1.7, v.scale * .13);
      for (var i = 1; i < 14; i++) {
        final at = v.at(_flight(a, b, i / 14));
        canvas.drawCircle(at, r + 1, pen..color = const Color(0xaa091d27));
        canvas.drawCircle(at, r, pen..color = _gold);
      }
      paintIcon(canvas, 'catapult', v.at(a), math.max(19.0, v.scale * 1.5), _gold);
    }
    // Labels last, on top of everything, at screen resolution.
    for (final MapEntry(key: id, value: text) in h.labels.entries) {
      if (id < 0 || id >= shapes.length) continue;
      final c = st._centerOf(id);
      final at = v.origin + Offset(c.dx, c.dy - 1.05) * v.scale;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontFamily: 'Roboto', fontSize: math.max(10, v.scale * 0.62), fontWeight: FontWeight.w800, color: const Color(0xff10202a)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: tp.width + 10, height: tp.height + 3), const Radius.circular(8));
      canvas.drawRRect(r.shift(const Offset(0, 1)), Paint()..color = const Color(0x66000000));
      canvas.drawRRect(r, Paint()..color = const Color(0xf2fff3d6));
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
      tp.dispose();
    }
    final ctl = w.controller;
    if (ctl != null) {
      for (final a in ctl._anims) {
        final start = a.start;
        if (start == null) continue;
        final t = (now - start) / a.duration;
        if (t < 0 || t > 1) continue;
        canvas.save();
        a.draw(canvas, v, t);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}

extension on _MapViewState {
  Offset _centerOf(int t) {
    final (x, y) = cellXY(_map!, _info!.territories[t].anchor);
    return Offset(x + 0.5, y + 0.5);
  }
}
