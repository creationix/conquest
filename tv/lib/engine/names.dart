// Deterministic fantasy names for territories, so players can say
// "I'm attacking Thornwick!" instead of pointing at the screen.

import 'rng.dart';

const _start = [
  'Ash',
  'Bel',
  'Cor',
  'Dun',
  'El',
  'Fen',
  'Gal',
  'Har',
  'Ister',
  'Kel',
  'Lor',
  'Mar',
  'Nor',
  'Oak',
  'Pel',
  'Quar',
  'Ros',
  'Sil',
  'Thorn',
  'Ul',
  'Val',
  'Wy',
  'Yar',
  'Zen',
  'Bram',
  'Cal',
  'Dra',
  'Eber',
  'Glen',
  'Hollow',
  'Iron',
  'Raven',
  'Stone',
  'Storm',
  'Wolf',
  'Amber',
  'Black',
  'Red',
  'Gold',
  'Frost',
];
const _end = [
  'mere',
  'wick',
  'ford',
  'moor',
  'vale',
  'gard',
  'holm',
  'stead',
  'ridge',
  'haven',
  'march',
  'fell',
  'wood',
  'crag',
  'shire',
  'mark',
  'dale',
  'reach',
  'burg',
  'more',
  'lund',
  'heim',
  'by',
  'ton',
  'wyn',
  'garth',
];

List<String> territoryNames(int seed, int count) {
  final rng = Rng(seed ^ 0x5eed);
  final used = <String>{};
  final out = <String>[];
  for (var i = 0; i < count; i++) {
    var name = '';
    for (var tries = 0; tries < 50; tries++) {
      final a = rng.pick(_start);
      var b = rng.pick(_end);
      if (a.toLowerCase().endsWith(b[0])) b = b.substring(1);
      name = a + b;
      if (!used.contains(name)) break;
    }
    used.add(name);
    out.add(name);
  }
  return out;
}
