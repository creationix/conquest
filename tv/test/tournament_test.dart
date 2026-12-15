import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/tournament.dart' as t;

void main() {
  test('city races collapse personalities and Domination tests all three', () {
    final weights = jsonDecode(File('tool/board_weights.json').readAsStringSync());
    expect(t.field(true, weights['domination']).map((e) => e.name).toSet(), hasLength(27));
    expect(t.field(false, weights['cities']).map((e) => e.name).toSet(), hasLength(9));
  });

  test('each pair exchanges seats and preserves total points across workers', () {
    const args = ['cities', '3', '2', 'mini', 'casual-current-balanced', 'expert-refined-balanced', 'strategic-full-balanced'];
    final all = t.run(args, 0, 1);
    final split = [...t.run(args, 0, 2), ...t.run(args, 1, 2)];
    expect(split, unorderedEquals(all));
    expect(all, hasLength(18));
    final a = t.Standing('a'), b = t.Standing('b');
    for (var i = 0; i < all.length; i++) {
      final row = jsonDecode(all[i]);
      expect(row['swap'], i.isOdd);
      if (i.isOdd) expect(row['seed'], jsonDecode(all[i - 1])['seed']);
      a.add(row, 0);
      b.add(row, 1);
    }
    expect(a.score + b.score, closeTo(1, 1e-9));
    expect(a.totals['active'], greaterThan(0));
    expect(a.csv('mini').split(',')[2], '18');
  });
}
