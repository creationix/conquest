// Round robin with paired seats. Run from tv/ after building the CLI.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/types.dart';

import 'board_lab.dart' show ValuePolicy;
import 'campaigns.dart' as arena;

class Entry {
  final int depth;
  final Personality style;
  final String variant;
  final arena.Policy choose;
  Entry(this.depth, this.style, this.variant, this.choose);
  String get name => '${arena.skills[depth - 1]}-$variant-${style.name}';
}

List<Entry> field(bool dom, Map<String, dynamic> weights) => [
  for (final depth in [1, 2, 3])
    for (final style in dom ? Personality.values : [Personality.balanced])
      for (final v in ['current', 'full', 'refined'])
        Entry(depth, style, v, v == 'current' ? chooseAction : ValuePolicy(weights, 32, v == 'full' ? 'dsctfra' : 'dsctfrah').choose),
];

Map<String, Object?> game(arena.Scenario c, Entry a, Entry b, bool swap) {
  final last = List.filled(c.players, -1);
  final actions = [for (var i = 0; i < 2; i++) <String, int>{}];
  List<bool>? behind;
  arena.Policy track(Entry entry, int side) => (s, p) {
    final move = entry.choose(s, p);
    if (move == null) return null;
    if (s.year >= 4 && behind == null) {
      final land = List.filled(c.players, 0);
      for (final t in s.territories) {
        if (t.owner >= 0) land[t.owner]++;
      }
      final lead = land.reduce((x, y) => x > y ? x : y);
      behind = [for (final n in land) n > 0 && n * 2 <= lead];
    }
    final m = actions[side];
    void add(String key) => m[key] = (m[key] ?? 0) + 1;
    if (s.year > 0 && last[p] != s.year) {
      last[p] = s.year;
      add('active');
    }
    if (['attack', 'offer', 'fireCatapult'].contains(move.type)) add(move.type);
    if (move.type == 'respond' && move.accept == true) add('accepted');
    return move;
  };
  final row = arena.play(c, track(a, 0), reference: track(b, 1), swap: swap, depth: a.depth, against: b.depth, styles: (first: a.style, second: b.style));
  bool first(int p) => c.seats.contains(p) != swap;
  if (behind != null) {
    for (var p = 0; p < c.players; p++) {
      if (!behind![p]) continue;
      final m = actions[first(p) ? 0 : 1];
      m['behind'] = (m['behind'] ?? 0) + 1;
      if (row['winner'] == p) m['comeback'] = 1;
    }
  }
  return {
    'a': a.name,
    'b': b.name,
    'swap': swap,
    'seed': c.settings.seed,
    'n': c.players,
    'level': c.settings.level,
    'chance': c.settings.chance,
    'outcome': row['outcome'],
    'years': row['years'],
    'stats': actions,
  };
}

List<String> run(List<String> args, int worker, int jobs) {
  final dom = args[0] == 'dom';
  final cases = int.parse(args[1]);
  final models = jsonDecode(File('tool/board_weights.json').readAsStringSync());
  final entries = field(dom, models[dom ? 'domination' : 'cities']).where((e) => args.length <= 4 || args.skip(4).contains(e.name)).toList();
  if (entries.length < 2 || (args.length > 4 && entries.length != args.length - 4)) throw ArgumentError('Check entry names');
  final lines = <String>[];
  var task = 0;
  for (var i = 0; i < entries.length; i++) {
    for (var j = i + 1; j < entries.length; j++) {
      for (var k = 0; k < cases; k++) {
        // Rotate the worker assignment each block so a multiple of six
        // workers does not pin every seven-lord game to the same workers.
        final index = task++;
        if ((index + index ~/ 24) % jobs != worker) continue;
        final c = arena.Scenario.at('${args[3]}-$i-$j', k);
        if (dom) c.settings.citiesToWin = 0;
        for (final swap in [false, true]) {
          lines.add(jsonEncode(game(c, entries[i], entries[j], swap)));
        }
      }
    }
  }
  return lines;
}

class Standing {
  final String name;
  Standing(this.name);
  final totals = <String, int>{};
  final years = <int>[];
  int wins = 0, caps = 0;
  int get games => years.length + caps;
  double get score => (wins + caps / 2) / games;
  void add(Map<String, dynamic> row, int side) {
    if (row['outcome'] == (side == 0 ? 'candidate' : 'reference')) wins++;
    if (row['outcome'].endsWith('-cap')) {
      caps++;
    } else {
      years.add(row['years']);
    }
    final stats = row['stats'][side] as Map<String, dynamic>;
    for (final e in stats.entries) {
      totals[e.key] = (totals[e.key] ?? 0) + (e.value as int);
    }
  }

  String csv(String label) {
    years.sort();
    final n = years.length;
    final median = n == 0 ? '' : (years[(n - 1) ~/ 2] + years[n ~/ 2]) / 2;
    final active = totals['active'] ?? 0;
    return [
      label,
      name,
      games,
      wins,
      years.length - wins,
      caps,
      (100 * score).toStringAsFixed(2),
      median,
      for (final k in ['attack', 'offer', 'accepted', 'fireCatapult']) active == 0 ? '' : (100 * (totals[k] ?? 0) / active).toStringAsFixed(2),
      totals['comeback'] ?? 0,
      totals['behind'] ?? 0,
    ].join(',');
  }
}

Future<void> standings(Iterable<String> paths) async {
  stdout.writeln(
    'round,entry,games,wins,losses,caps,score_pct,median_completed_years,attacks_per_100,offers_per_100,accepted_per_100,shots_per_100,comeback_wins,behind_seats',
  );
  for (final path in paths) {
    final table = <String, Standing>{};
    await for (final line in File(path).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
      final row = jsonDecode(line) as Map<String, dynamic>;
      for (final side in [0, 1]) {
        final name = row[side == 0 ? 'a' : 'b'] as String;
        table.putIfAbsent(name, () => Standing(name)).add(row, side);
      }
    }
    final ordered = table.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    for (final entry in ordered) {
      stdout.writeln(entry.csv(File(path).uri.pathSegments.last.split('.').first));
    }
  }
}

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == 'standings') return standings(args.skip(1));
  if (args.length < 4 || !['dom', 'cities'].contains(args.first) || int.parse(args[1]) <= 0 || int.parse(args[2]) <= 0) {
    throw ArgumentError('dom|cities CASES_PER_PAIR JOBS SEED [entries...]');
  }
  final jobs = int.parse(args[2]);
  final chunks = await Future.wait([for (var i = 0; i < jobs; i++) Isolate.run(() => run(args, i, jobs))]);
  for (final chunk in chunks) {
    for (final line in chunk) {
      stdout.writeln(line);
    }
  }
}
