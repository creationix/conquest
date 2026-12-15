import 'dart:typed_data';

import 'core_native.dart' if (dart.library.js_interop) 'core_web.dart' as core;
import 'map.dart';

export 'core_native.dart' if (dart.library.js_interop) 'core_web.dart' show assess, valuePlan, describe, fleet, plan, polish, words;

// Encantis scratch ABI. 32 header words, then one 12-word record per
// territory and variable length neighbor and sea lists. Never retain this
// buffer across calls. Both kernels finish before control returns to Dart.
int row(int t) => 32 + 12 * t;

Int32List board(MapInfo map, int players) {
  final n = map.territories.length;
  if (n > 128 || players > 7) throw RangeError('Unsupported board ($n lands, $players players)');
  final w = core.words;
  w[0] = n;
  w[1] = players;
  var cursor = row(n);
  for (final t in map.territories) {
    final base = row(t.id);
    w[base + 2] = cursor;
    w[base + 3] = t.neighbors.length;
    w.setAll(cursor, t.neighbors);
    cursor += t.neighbors.length;
  }
  w[15] = cursor;
  return w;
}
