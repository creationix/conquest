// Reproducible self-play and paired comparisons. See docs/campaigns.md.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rng.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';

typedef Policy = Action? Function(GameState, int);
typedef Row = Map<String, Object?>;

const skills = ['casual', 'strategic', 'expert'];

typedef Styles = ({Personality first, Personality second});
const standard = (first: Personality.balanced, second: Personality.balanced);

class Scenario {
  final int index, players;
  final Settings settings;
  final Set<int> seats;
  Scenario(this.index, this.players, this.settings, this.seats);

  // Each block of 24 covers every level x player count once. Sample each
  // other setting without replacement from its own independently shuffled bag.
  factory Scenario.at(String suite, int index) {
    final cell = index % 24, round = index ~/ 24;
    final level = cell ~/ 6 + 1, players = cell % 6 + 2;
    T draw<T>(String dimension, List<T> options) {
      final rng = Rng(hashSeed('$suite/$cell/$dimension/${round ~/ options.length}'));
      return rng.shuffle([...options])[round % options.length];
    }

    const scales = ['low', 'medium', 'high'];
    final world = draw('world', ['small', 'medium', 'large', if (level >= 3) 'classic']);
    final settings = Settings(
      seed: '$suite-$index',
      level: level,
      selection: draw('lands', ['deal', 'pick']),
      chance: draw('chance', scales),
      abundance: draw('resources', scales),
      citiesToWin: draw('cities', [3, 4, 5, 6]),
      map: world == 'classic' ? MapChoice(kind: 'classic') : MapChoice(size: world, water: draw('water', scales)),
    );
    final order = Rng(hashSeed('seats/$suite/$index')).shuffle(List.generate(players, (i) => i));
    return Scenario(index, players, settings, order.take(players ~/ 2).toSet());
  }
}

Row play(
  Scenario c,
  Policy candidate, {
  Policy? reference,
  bool swap = false,
  int years = 80,
  IOSink? trace,
  int depth = 2,
  int against = 2,
  Styles styles = standard,
}) {
  bool testing(int p) => reference == null || c.seats.contains(p) != swap;
  var s = createGame(c.settings, [
    for (var i = 0; i < c.players; i++)
      PlayerSetup(colors[i].name, i, true, personality: testing(i) ? styles.first : styles.second, aiDepth: testing(i) ? depth : against),
  ]);
  final counts = <String, int>{};
  final boats = <String, int>{};
  final shots = <String, int>{};
  final first = s.order.first;
  var steps = 0;
  while (s.phase != 'over' && s.year <= years && steps < 20000) {
    Action? action;
    for (final p in actors(s)) {
      action = (testing(p) ? candidate : reference!)(s, p);
      if (action != null) {
        if (action.player != p) throw StateError('Wrong actor: $action for seat $p');
        break;
      }
    }
    if (action == null) throw StateError('No action in ${s.phase} at step $steps');
    trace?.writeln(jsonEncode({'state': s.toJson(), 'action': action.toJson(), 'candidate': testing(action.player)}));
    final key = switch (action.type) {
      'build' => 'build-${action.item}',
      'ship' => 'ship-${action.move!.kind}',
      'respond' => action.accept == true ? 'accepted' : 'declined',
      _ => action.type,
    };
    if (action.type == 'fireCatapult') {
      final shot = '${testing(action.player) ? "candidate" : "reference"}-${action.item}';
      shots[shot] = (shots[shot] ?? 0) + 1;
    }
    counts[key] = (counts[key] ?? 0) + 1;
    // Do not use nextAi's UI recovery path: illegal decisions must fail here.
    final next = tryApply(s, action);
    if (next.error != null || next.state.version <= s.version) {
      throw StateError('Step $steps ${s.phase}: ${action.toJson()} -> ${next.error ?? "no progress"}');
    }
    void countBoat(String kind) {
      final key = '${testing(action!.player) ? "candidate" : "reference"}-$kind';
      boats[key] = (boats[key] ?? 0) + 1;
    }

    if (action.type == 'build' && action.item == 'boat') countBoat('build-${action.pay}');
    if (action.type == 'ship' && action.move!.kind == 'boat') countBoat('ship');
    if (action.type == 'attack' && s.conquest.plan?.force?.kind == 'boat') {
      final t = s.conquest.plan!.target;
      countBoat(next.state.territories[t].owner == action.player ? 'won' : 'lost');
    }
    s = next.state;
    steps++;
  }
  final won = s.phase == 'over';
  return {
    'case': c.index,
    'players': c.players,
    'settings': c.settings.toJson(),
    'candidateSeats': [
      for (var i = 0; i < c.players; i++)
        if (testing(i)) i,
    ],
    'first': first,
    'winner': won ? s.winner : null,
    'outcome': !won
        ? (steps == 20000 ? 'step-cap' : 'year-cap')
        : testing(s.winner)
        ? 'candidate'
        : 'reference',
    if (!won)
      'survivors': [
        for (final p in s.players)
          if (p.alive) {'seat': p.id, 'lands': territoriesOf(s, p.id).length, 'cities': cityCount(s, p.id), 'stock': p.stock.toJson()},
      ],
    'years': math.min(s.year, years),
    'steps': steps,
    'actions': counts,
    if (boats.isNotEmpty) 'boats': boats,
    if (shots.isNotEmpty) 'shots': shots,
  };
}

List<Row> batch(
  String suite,
  int start,
  int end,
  int stride,
  int years,
  Policy? reference,
  IOSink? trace,
  int depth,
  int against,
  bool domination,
  Styles styles,
  bool naval,
  Policy candidate,
) {
  final rows = <Row>[];
  for (var i = start; i < end; i += stride) {
    // Use the level 3 and 4 half of each block of 24 original seeds.
    final c = Scenario.at(suite, naval ? i ~/ 12 * 24 + 12 + i % 12 : i);
    if (domination) c.settings.citiesToWin = 0;
    for (final swap in [false, if (reference != null) true]) {
      try {
        final row = play(
          c,
          candidate,
          reference: reference,
          swap: swap,
          styles: styles,
          years: years,
          trace: trace,
          depth: depth,
          against: against == 0 ? depth : against,
        );
        row['style'] = styles.first.name;
        if (reference != null) row['opponentStyle'] = styles.second.name;
        row['skill'] = skills[depth - 1];
        if (reference != null) row['against'] = skills[(against == 0 ? depth : against) - 1];
        rows.add(row);
      } catch (e) {
        throw StateError('${c.settings.seed} swap=$swap: $e');
      }
    }
  }
  return rows;
}

Future<void> runCampaigns(List<String> args, {Policy? reference, Policy candidate = chooseAction}) async {
  final opts = {
    'cases': '24',
    'start': '0',
    'jobs': '1',
    'years': '80',
    'seed': 'training',
    'trace': '',
    'skill': 'strategic',
    'against': '',
    'naval': 'false',
    'domination': 'false',
    'style': 'balanced',
    'opponent-style': 'balanced',
  };
  for (final arg in args) {
    final parts = arg.split('=');
    if (!arg.startsWith('--') || parts.length != 2 || !opts.containsKey(parts.first.substring(2))) {
      throw ArgumentError('Expected --option=value. Defaults: $opts');
    }
    opts[parts.first.substring(2)] = parts.last;
  }
  final n = int.parse(opts['cases']!), start = int.parse(opts['start']!), years = int.parse(opts['years']!);
  final jobs = math.min(n, int.parse(opts['jobs']!));
  final suite = opts['seed']!, trace = opts['trace']!;
  if (n < 1 || start < 0 || years < 1 || jobs < 1 || jobs > 24 || (trace.isNotEmpty && n != 1)) {
    throw ArgumentError('Use positive cases/years, nonnegative start, 1–24 jobs and --cases=1 for traces');
  }
  final depth = skills.indexOf(opts['skill']!) + 1;
  final against = skills.indexOf(opts['against']!) + 1;
  final naval = bool.parse(opts['naval']!);
  final domination = bool.parse(opts['domination']!);
  final styles = (first: Personality.values.byName(opts['style']!), second: Personality.values.byName(opts['opponent-style']!));
  if (styles != standard && !domination) throw ArgumentError('Personalities require --domination=true');
  if (styles.second != Personality.balanced && against == 0) throw ArgumentError('Supply --against for an opponent style');
  if (depth == 0 || (opts['against']!.isNotEmpty && (against == 0 || reference != null))) {
    throw ArgumentError('Choose --skill and --against from $skills. A reference file replaces --against.');
  }
  final opponent = against == 0 ? reference : chooseAction;
  final rows = <Row>[];
  if (trace.isNotEmpty) {
    final sink = File(trace).openWrite();
    try {
      rows.addAll(batch(suite, start, start + n, 1, years, opponent, sink, depth, against, domination, styles, naval, candidate));
    } finally {
      await sink.close();
    }
  } else {
    final shards = await Future.wait([
      for (var j = 0; j < jobs; j++)
        Isolate.run(() => batch(suite, start + j, start + n, jobs, years, opponent, null, depth, against, domination, styles, naval, candidate)),
    ]);
    for (var i = 0; i < n; i++) {
      final legs = opponent == null ? 1 : 2;
      rows.addAll(shards[i % jobs].getRange(i ~/ jobs * legs, (i ~/ jobs + 1) * legs));
    }
  }
  for (final row in rows) {
    stdout.writeln(jsonEncode(row));
  }
  void report(String label, List<Row> group) {
    final caps = group.where((r) => r['winner'] == null).length;
    final completed = group.where((r) => r['winner'] != null).map((r) => r['years'] as int).toList()..sort();
    final wins = group.where((r) => r['outcome'] == 'candidate').length;
    final score = opponent == null
        ? ''
        : '  wins $wins  reference ${completed.length - wins}  candidate score ${((wins + caps / 2) * 100 / group.length).toStringAsFixed(1)}%';
    stderr.writeln('$label  games ${group.length}  capped $caps  median years ${completed.isEmpty ? "-" : completed[completed.length ~/ 2]}$score');
  }

  report(against == 0 ? 'All' : '${skills[depth - 1]} ${styles.first.name} vs ${skills[against - 1]} ${styles.second.name}', rows);
  final groups = <String, List<Row>>{};
  for (final row in rows) {
    final settings = row['settings'] as Row;
    final map = settings['map'] as Row;
    for (final key in [
      'players ${row['players']}',
      for (final field in ['level', 'chance', 'selection', 'abundance', 'citiesToWin']) '$field ${settings[field]}',
      if (map['kind'] == 'classic') 'map classic' else ...['map ${map['size']}', 'water ${map['water']}'],
    ]) {
      (groups[key] ??= []).add(row);
    }
  }
  for (final key in groups.keys.toList()..sort()) {
    report(key, groups[key]!);
  }
}

Future<void> main(List<String> args) => runCampaigns(args);
