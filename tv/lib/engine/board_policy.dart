part of 'ai.dart';

// Fixed-point coefficients from tool/board_weights.json in feature order.
const _dominationPolicy = ValuePolicy.refined([-9347, 8638, 24345, 2712, 12868, 21124, 19381, 21586, 19423, 12019, 24605, 2753, -17357, -10185, 5574, 8261]);
const _citiesPolicy = ValuePolicy.refined([-2693, 59436, 22243, -271, 22184, 0, 23438, 12969, 15368, 11031, 17495, 2142, -18975, -28225, 6411, 14029]);

const fields = [
  'lands',
  'cities',
  'gear',
  'horses',
  'boats',
  'catapults',
  'gold',
  'iron',
  'coal',
  'timber',
  'pastures',
  'links',
  'exposed',
  'exposedCities',
  'secureBorders',
  'stock',
];
const sites = {'gold': 1, 'iron': 2, 'coal': 3, 'timber': 4, 'horses': 5};

void metadata(GameState s) {
  final w = core.words;
  for (var i = 0; i < s.territories.length; i++) {
    final t = s.territories[i];
    w[16000 + i] = (sites[t.site] ?? 0) + (t.catapult ? 8 : 0);
  }
}

class ValuePolicy {
  final List<int> weights;
  final int influence;
  final String phases;
  // Same settings as the tournament finalist. See docs/board-value.md.
  const ValuePolicy.refined(this.weights) : influence = 32, phases = 'dsctfrah';
  ValuePolicy(Map<String, dynamic> model, this.influence, this.phases) : weights = [for (final key in fields) ((model[key] as num) * 100000).round()];

  void prepare(GameState s) {
    metadata(s);
    core.words.setAll(16240, weights);
  }

  Action? choose(GameState s, int p) {
    // In volatile games, use learned rankings only for early conquests.
    final earlyOnly = phases.contains('h') && s.settings.chance == 'high';
    if (earlyOnly && s.year > 8) return classicAction(s, p);
    void plan() {
      prepare(s);
      core.words[16256] = phases.contains('a') && s.settings.chance == 'high' ? 10 : influence;
      core.words[16257] = phases.contains('f') ? 1 : 0;
      core.words[16258] = phases.contains('r') ? 1 : 0;
      core.valuePlan();
    }

    final move = classicAction(s, p, planner: influence == 0 ? null : plan);
    if (earlyOnly || move == null) return move;
    if (phases.contains('d') && move.type == 'build' && (move.item == 'city' || move.item == 'weapon')) {
      return place(s, p, move);
    }
    if (phases.contains('s') && move.type == 'done' && s.phase == 'shipment' && s.settings.level >= 4) return ship(s, p, move);
    if (phases.contains('c') && move.type == 'fireCatapult') return shot(s, p, move);
    if (phases.contains('t')) {
      if (move.type == 'offer' && move.to!.length == 1 && decline(s, p, move.to!.single, move.give!, move.get!)) return Action('ready', p, ready: true);
      if (move.type == 'respond' && move.accept == true) {
        final o = s.trade.offers.firstWhere((x) => x.id == move.offer);
        if (decline(s, p, o.from, o.get, o.give)) return Action('respond', p, offer: o.id, accept: false);
      }
    }
    return move;
  }

  // A spare shipment can improve the next conquest without spending goods.
  Action ship(GameState s, int p, Action fallback) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    core.assess();
    final w = core.words;
    var high = w[16] + 7000;
    var best = fallback;
    for (final from in territoriesOf(s, p)) {
      final src = core.row(from);
      if (w[src + 4] + w[src + 5] == 0) continue;
      for (final to in neighbors(s, from)) {
        if (!owns(s, p, to)) continue;
        final dst = core.row(to);
        for (final field in [4, 5]) {
          if (w[src + field] == 0 || w[dst + field] != 0) continue;
          w[src + field] = 0;
          w[dst + field] = 1;
          core.assess();
          w[src + field] = 1;
          w[dst + field] = 0;
          if (w[16] > high) {
            high = w[16];
            best = Action(
              'ship',
              p,
              move: Move(field == 4 ? 'horse' : 'weapon', from: from, to: to),
            );
          }
        }
      }
    }
    return best;
  }

  // Re-evaluate only when a shot has already been selected. Favor the
  // tactical choice unless another piece gives a substantial advantage.
  Action shot(GameState s, int p, Action fallback) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    final w = core.words;
    var best = fallback, high = -1 << 30;
    for (final t in catapultTargets(s, p).keys) {
      for (final piece in shotOptions(s.territories[t])) {
        final i = switch (piece) {
          'horse' => core.row(t) + 4,
          'weapon' => core.row(t) + 5,
          'city' => core.row(t) + 6,
          'boat' => core.row(t) + 7,
          _ => 16000 + t,
        };
        final amount = piece == 'catapult' ? 8 : 1;
        w[i] -= amount;
        core.assess();
        w[i] += amount;
        final v = w[16] + (t == fallback.target && piece == fallback.item ? 14000 : 0);
        if (v > high) {
          high = v;
          best = Action('fireCatapult', p, target: t, item: piece);
        }
      }
    }
    return best;
  }

  // One-for-one swaps preserve stock totals. Project the new builds
  // unlocked by the deal before agreeing to help the strongest rival.
  int unlock(GameState s, int p, Stock give, Stock get) {
    final stock = s.players[p].stock;
    final after = stock.copy();
    for (final g in goods) {
      after[g] += get[g] - give[g];
    }
    var best = 0;
    for (final item in ['city', 'weapon', 'boat']) {
      final costs = recipes(s.settings.level, item);
      if (costs.any((r) => canPay(stock, r.cost)) || !costs.any((r) => canPay(after, r.cost))) continue;
      encodeBoard(s, p, naval: false);
      prepare(s);
      core.assess();
      final w = core.words, base = w[16];
      final field = item == 'city'
          ? 6
          : item == 'weapon'
          ? 5
          : 7;
      for (final t in territoriesOf(s, p)) {
        if (!canPlace(s, p, item, t)) continue;
        final i = core.row(t) + field;
        w[i]++;
        core.assess();
        w[i]--;
        best = math.max(best, w[16] - base);
      }
    }
    return best;
  }

  bool decline(GameState s, int p, int q, Stock give, Stock get) {
    if (!s.players[q].ai) return false;
    encodeBoard(s, p, naval: false);
    prepare(s);
    core.assess();
    final ours = core.words[16];
    core.words[10] = q;
    core.assess();
    if (core.words[16] < ours) return false;
    return unlock(s, q, get, give) > unlock(s, p, give, get) + 15000;
  }

  // Compare locations at identical cost. Keep tactical preferences on close calls.
  Action place(GameState s, int p, Action move) {
    encodeBoard(s, p, naval: false);
    prepare(s);
    final w = core.words;
    final item = move.item!;
    final offset = item == 'city' ? 6 : 5;
    var best = move.territory!, high = -1 << 30;
    for (final t in territoriesOf(s, p)) {
      if (!canPlace(s, p, item, t)) continue;
      final i = core.row(t) + offset;
      w[i] = 1;
      core.assess();
      w[i] = 0;
      final score = w[16] + (move.territory == t ? 10000 : 0);
      if (score > high) {
        best = t;
        high = score;
      }
    }
    return Action('build', p, item: item, territory: best, pay: move.pay);
  }
}
