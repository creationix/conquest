// ignore_for_file: avoid_print
// Checks the pruned stops against the true fewest, by trying every smaller set
// of stops on lands small enough to search: dart run tool/aim_exact.dart [maps per size]

import 'package:conquest_tv/engine/map.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart' show mapSizes;
import 'package:conquest_tv/ui/aim.dart';

void main(List<String> args) {
  final per = args.isEmpty ? 5 : int.parse(args.first);
  var lands = 0, searched = 0, beaten = 0, greedyTotal = 0, bestTotal = 0;
  for (var s = 1; s <= per; s++) {
    for (final size in mapSizes.values) {
      for (final land in const [0.40, 0.52, 0.62, 0.72, 0.90]) {
        final map = generateMap(
          Rng(s * 104729 + size.width + (land * 100).round()),
          width: size.width,
          height: size.height,
          territories: size.territories,
          land: land,
        );
        final aim = Aim.fewest(map, budget: const bool.fromEnvironment('exact') ? 20000 : 0);
        for (final MapEntry(key: id, value: cands) in aim.candidatesByRegion.entries) {
          if (id < 0) continue; // Waters are too big to search every set.
          lands++;
          final kept = [
            for (final c in cands)
              if ((c.isEven ? aim.h : aim.v)[c >> 1]) c,
          ];
          // Search every set smaller than the kept one, while that stays small.
          if (_choose(cands.length, kept.length - 1) > 200000) continue;
          searched++;
          var best = kept.length;
          for (var k = 0; k < kept.length && best == kept.length; k++) {
            if (_anySubset(cands, k, (set) => aim.servedWith(id, set))) best = k;
          }
          greedyTotal += kept.length;
          bestTotal += best;
          if (best < kept.length) beaten++;
        }
      }
    }
  }
  print(
    '$lands lands; $searched searched exhaustively; greedy kept more stops than needed on $beaten'
    ' (stops kept $greedyTotal, fewest possible $bestTotal)',
  );
}

int _choose(int n, int k) {
  if (k < 0) return 0;
  var r = 1;
  for (var i = 0; i < k; i++) {
    r = r * (n - i) ~/ (i + 1);
  }
  return r;
}

bool _anySubset(List<int> items, int k, bool Function(List<int>) test) {
  final pick = <int>[];
  bool go(int from) {
    if (pick.length == k) return test(pick);
    for (var i = from; i <= items.length - (k - pick.length); i++) {
      pick.add(items[i]);
      if (go(i + 1)) return true;
      pick.removeLast();
    }
    return false;
  }

  return go(0);
}
