// Matched offers at the start of trade. Never play a hypothetical offer
// into the source campaign or infer human preferences from an acceptance.
import 'dart:convert';
import 'dart:io';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

import 'campaigns.dart';

class _Offers {
  int offers = 0, newOptions = 0, cities = 0;

  void sample(GameState s, int human, Policy policy) {
    for (final p in actors(s)) {
      if (p == human) continue;
      final move = policy(s, p);
      if (move == null || move.type != 'offer' || !move.to!.contains(human)) continue;
      final pending = apply(s, move);
      final id = pending.trade.offers.singleWhere((o) => o.to == human).id;
      final after = apply(pending, Action('respond', human, offer: id, accept: true));
      final before = affordable(s, human);
      final unlocked = affordable(after, human).where((item) => !before.contains(item));
      offers++;
      if (unlocked.isNotEmpty) newOptions++;
      if (unlocked.contains('city')) cities++;
      break;
    }
  }

  Row toJson() => {'offers': offers, 'newBuildOptions': newOptions, 'newCityOption': cities};
}

void auditTrades(Policy reference, int cases) {
  if (cases < 1) throw ArgumentError('Use --trades=<positive number of cases>');
  final old = _Offers(), candidate = _Offers();
  var opportunities = 0;
  for (var i = 0; i < cases; i++) {
    final c = Scenario.at('market', i);
    if (c.players < 3 || c.settings.level < 2) continue;
    var lastYear = 0;
    play(c, (s, p) {
      if (s.phase == 'trade' && lastYear != s.year) {
        lastYear = s.year;
        final human = (i + s.year) % c.players;
        if (s.players[human].alive) {
          opportunities++;
          final snapshot = s.copy();
          snapshot.players[human].ai = false;
          old.sample(snapshot, human, reference);
          candidate.sample(snapshot, human, chooseAction);
        }
      }
      return chooseAction(s, p);
    });
  }
  stdout.writeln(jsonEncode({'opportunities': opportunities, 'reference': old, 'candidate': candidate}));
}
