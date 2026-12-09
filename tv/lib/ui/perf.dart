// Profiling, only in builds made for it:
//   flutter build apk --profile --dart-define=PERF=true [--dart-define=PERF_DEMO=true]
// PERF logs frame times every five seconds (adb logcat -s flutter); PERF_DEMO
// starts the app in a game among seven computer lords on a large map, not saved.

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const perfLog = bool.fromEnvironment('PERF');
const perfDemo = bool.fromEnvironment('PERF_DEMO');

/// With PERF_DEMO: Red is a person, so the game soon waits, idle, on Red.
const perfIdle = bool.fromEnvironment('PERF_IDLE');

class Perf {
  /// What is on screen, to tell the reports apart.
  static String label = 'start';
  static final _build = <int>[], _raster = <int>[];
  static var _slow = 0;

  /// Time spent in a piece of the app's own work, by name.
  static final _work = <String, List<int>>{};

  /// How often each named part of the screen was painted.
  static final _paints = <String, int>{};
  static void painted(String name) => _paints[name] = (_paints[name] ?? 0) + 1;

  /// [child], counted under [name] each time it is painted, when profiling.
  static Widget count(String name, Widget child) => perfLog ? _Count(name, child) : child;

  static void start() {
    if (!perfLog) return;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        final b = t.buildDuration.inMicroseconds, r = t.rasterDuration.inMicroseconds;
        _build.add(b);
        _raster.add(r);
        if (t.totalSpan.inMicroseconds > 16667) _slow++;
      }
    });
    Timer.periodic(const Duration(seconds: 5), (_) => _report());
  }

  /// Times [f] under [name], when profiling.
  static T time<T>(String name, T Function() f) {
    if (!perfLog) return f();
    final w = Stopwatch()..start();
    final out = f();
    (_work[name] ??= []).add(w.elapsedMicroseconds);
    return out;
  }

  static String _stats(List<int> us) {
    if (us.isEmpty) return '-';
    final s = [...us]..sort();
    String ms(int x) => (x / 1000).toStringAsFixed(1);
    return 'p50 ${ms(s[s.length ~/ 2])} p90 ${ms(s[(s.length * 0.9).floor()])} max ${ms(s.last)}';
  }

  static void _report() {
    final n = _build.length;
    final work = [for (final e in _work.entries) '${e.key} n=${e.value.length} ${_stats(e.value)}'].join(' | ');
    final paints = [for (final e in _paints.entries) '${e.key} ${e.value}'].join(' ');
    // ignore: avoid_print
    print('PERF [$label] frames $n slow $_slow · build ${_stats(_build)} · raster ${_stats(_raster)} ms${work.isEmpty ? '' : ' · $work'} · painted $paints');
    _paints.clear();
    _build.clear();
    _raster.clear();
    _work.clear();
    _slow = 0;
  }
}

class _Count extends SingleChildRenderObjectWidget {
  final String name;
  const _Count(this.name, Widget child) : super(child: child);
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCount(name);
  @override
  void updateRenderObject(BuildContext context, _RenderCount r) => r.name = name;
}

class _RenderCount extends RenderProxyBox {
  String name;
  _RenderCount(this.name);
  @override
  void paint(PaintingContext context, Offset offset) {
    Perf.painted(name);
    super.paint(context, offset);
  }
}
