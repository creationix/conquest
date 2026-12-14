// The goal is checked at year's end. A temporary lead isn't a win.
import 'package:flutter/widgets.dart';

import '../engine/types.dart';
import 'icons.dart';
import 'widgets.dart';

class Standings extends StatelessWidget {
  const Standings(this.game, {super.key, this.closeRaceOnly = false});
  final GameState game;
  final bool closeRaceOnly;

  @override
  Widget build(BuildContext context) {
    final goal = game.settings.citiesToWin;
    final finished = game.phase == 'over';
    final cities = List.filled(game.players.length, 0);
    for (final land in game.territories) {
      if (land.owner >= 0 && land.city) cities[land.owner]++;
    }
    final players = game.players.where((p) => p.alive || finished).toList()
      ..sort((a, b) {
        if (a.alive != b.alive) return a.alive ? -1 : 1;
        final difference = cities[b.id] - cities[a.id];
        return difference == 0 ? a.id.compareTo(b.id) : difference;
      });
    final first = players.first;
    final high = cities[first.id];
    if (closeRaceOnly && high < goal - 1) return const SizedBox.shrink();
    final tied = players.length > 1 && cities[players[1].id] == high;
    final note = high < goal
        ? 'Reach $goal cities and lead at year’s end.'
        : tied
        ? 'Tied at $high. Break the tie to win this year.'
        : '${first.name} wins this year if the scores hold.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (closeRaceOnly) const SizedBox(height: 16),
        Text(finished ? 'FINAL STANDINGS' : 'CITIES TO WIN  ·  $goal', style: tSmall.copyWith(letterSpacing: 1.2, color: accent)),
        const SizedBox(height: 6),
        for (final p in players)
          Semantics(
            excludeSemantics: true,
            label: '${p.name}, ${p.alive ? "${cities[p.id]} cities" : "eliminated"}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Dot(lordFill(p.color), size: 11),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.alive ? tBody : tMuted),
                  ),
                  if (!p.alive)
                    const Text('Out', style: tSmall)
                  else ...[
                    for (var i = 0; i < goal; i++) GameIcon('city', size: 17, color: i < cities[p.id] ? accent : const Color(0xff466470)),
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${cities[p.id]}',
                        textAlign: TextAlign.right,
                        style: tBody.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (!finished) ...[const SizedBox(height: 6), Text(note, style: tMuted)],
      ],
    );
  }
}
