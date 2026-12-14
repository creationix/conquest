// City races score at year's end. Domination tracks surviving lords and their lands.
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
    final domination = game.settings.domination;
    final goal = game.settings.citiesToWin;
    final finished = game.phase == 'over';
    final scores = List.filled(game.players.length, 0);
    for (final land in game.territories) {
      if (land.owner >= 0 && (domination || land.city)) scores[land.owner]++;
    }
    final players = game.players.where((p) => p.alive || finished).toList()
      ..sort((a, b) {
        if (a.alive != b.alive) return a.alive ? -1 : 1;
        final difference = scores[b.id] - scores[a.id];
        return difference == 0 ? a.id.compareTo(b.id) : difference;
      });
    final first = players.first;
    final high = scores[first.id];
    if (closeRaceOnly && (domination ? players.length > 2 : high < goal - 1)) return const SizedBox.shrink();
    final tied = players.length > 1 && scores[players[1].id] == high;
    String scoreLabel(int count) {
      final unit = domination ? (count == 1 ? 'land' : 'lands') : (count == 1 ? 'city' : 'cities');
      return '$count $unit';
    }

    final note = domination
        ? 'Win by taking each rival’s last land. Unclaimed lands are optional.'
        : high < goal
        ? 'Reach $goal cities and lead at year’s end.'
        : tied
        ? 'Tied at $high. Break the tie to win this year.'
        : '${first.name} wins this year if the scores hold.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (closeRaceOnly) const SizedBox(height: 16),
        Text(
          finished
              ? 'FINAL STANDINGS'
              : domination
              ? 'DOMINATION  ·  ${players.length} LORDS LEFT'
              : 'CITIES TO WIN  ·  $goal',
          style: tSmall.copyWith(letterSpacing: 1.2, color: accent),
        ),
        const SizedBox(height: 6),
        for (final p in players)
          Semantics(
            excludeSemantics: true,
            label: '${p.name}, ${p.alive ? scoreLabel(scores[p.id]) : "eliminated"}',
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
                  else if (domination) ...[
                    GameIcon('shield', size: 15, color: lordFill(p.color)),
                    const SizedBox(width: 5),
                    Text(scoreLabel(scores[p.id]), style: tBody),
                  ] else ...[
                    for (var i = 0; i < goal; i++) GameIcon('city', size: 17, color: i < scores[p.id] ? accent : const Color(0xff466470)),
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${scores[p.id]}',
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
