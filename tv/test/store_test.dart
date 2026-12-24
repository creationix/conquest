// Saved games: the old single save carries over, every game is kept, names
// are kept and never repeated, and a finished game is let go.

import 'dart:convert';
import 'dart:io';

import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/ui/saves_screen.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

GameState game(String seed, {int people = 2}) {
  final settings = defaultSettings()..seed = seed;
  return createGame(settings, [for (var i = 0; i < 4; i++) PlayerSetup(colors[i].name, i, i >= people)]);
}

void main() {
  test('import TypeScript saves once and keep the current Flutter game', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final current = Store.newGame(game('current'));
    final source = {
      'conquest-games': jsonEncode([
        for (final id in ['missing', 'old']) SavedGame(id: id, name: 'Family', played: 123, year: 1, humans: [0]).toJson(),
      ]),
      'conquest-game:old': File('test/browser_save.json').readAsStringSync(),
    };
    await Store.importBrowserGames((k) => source[k]);
    expect(Store.games().first.id, current);
    expect(Store.games().last.name, 'Family');
    expect(Store.loadGame('web-old')!.settings.seed, 'ALPHA1');
    Store.deleteGame('web-old');
    await Store.importBrowserGames((k) => source[k]);
    expect(Store.games().single.id, current);
  });

  test('the game saved before there was a list joins the list', () async {
    final old = game('family');
    SharedPreferences.setMockInitialValues({'game': jsonEncode(old.toJson())});
    await Store.init();
    final games = Store.games();
    expect(games, hasLength(1));
    expect(games.single.humans, [0, 1]);
    expect(Store.loadGame(games.single.id)!.settings.seed, 'family');
    // Done once: the old key is gone.
    await Store.init();
    expect(Store.games(), hasLength(1));
  });

  test('every game is kept, and keeps its name as it is played', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final a = Store.newGame(game('a'));
    Store.renameGame(a, 'Family night');
    final b = Store.newGame(game('b', people: 1));
    final c = Store.newGame(game('c'));
    expect([for (final g in Store.games()) g.id], [c, b, a]);
    final bName = Store.games().firstWhere((g) => g.id == b).name;
    // Playing on keeps its name and moves it to the top.
    Store.saveGame(a, game('a'));
    Store.saveGame(b, game('b', people: 1)..year = 3);
    expect([for (final g in Store.games()) g.id], [b, a, c]);
    expect(Store.games()[1].name, 'Family night');
    expect(Store.games().first.name, bName);
    // A blank name changes nothing.
    Store.renameGame(a, '  ');
    expect(Store.games()[1].name, 'Family night');
  });

  test('suggested names differ each time and from other games', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final a = Store.newGame(game('a'));
    final other = Store.games().single.name;
    final b = Store.newGame(game('b'));
    var name = Store.games().first.name;
    final seen = {name};
    var variant = 0;
    for (var i = 0; i < 5; i++) {
      (name, variant) = Store.suggestName(b, name, variant);
      Store.renameGame(b, name);
      expect(name, isNot(other));
      seen.add(name);
    }
    expect(seen, hasLength(6));
    expect(Store.games().firstWhere((g) => g.id == a).name, other);
  });

  test('suggested names are not repeated', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    Store.newGame(game('same'));
    Store.newGame(game('same'));
    final names = [for (final g in Store.games()) g.name];
    expect(names.toSet(), hasLength(2));
    expect(names.any((n) => n.endsWith(' II')), isTrue);
  });

  test('a summary shows the level and goal, also for games saved before it did', () async {
    final s = game('old')..settings.level = 3;
    s.settings.citiesToWin = 0;
    SharedPreferences.setMockInitialValues({
      'game:old': jsonEncode(s.toJson()),
      'games': jsonEncode([
        {'id': 'old', 'name': 'Old', 'named': true, 'played': 123, 'year': 2, 'humans': [0, 1]},
      ]),
    });
    await Store.init();
    expect(describeGame(Store.games().single), startsWith('Advanced · Domination · 2 people · Year 2 · Played on '));
    final id = Store.newGame(game('new', people: 1));
    expect(describeGame(Store.games().firstWhere((g) => g.id == id)), 'Intermediate · 3 cities · 1 person · Year 1 · Played today');
  });

  test('a finished game is let go', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final s = game('done');
    final id = Store.newGame(s);
    s.phase = 'over';
    Store.saveGame(id, s);
    expect(Store.games(), isEmpty);
  });

  test('when a game was played reads naturally', () {
    final now = DateTime(2026, 12, 8, 10);
    int at(DateTime d) => d.millisecondsSinceEpoch;
    expect(playedWhen(at(DateTime(2026, 12, 8, 1)), now: now), 'today');
    expect(playedWhen(at(DateTime(2026, 12, 7, 23)), now: now), 'yesterday');
    expect(playedWhen(at(DateTime(2026, 12, 4)), now: now), 'on Friday');
    expect(playedWhen(at(DateTime(2026, 11, 20)), now: now), 'on Nov 20');
    expect(playedWhen(at(DateTime(2025, 11, 20)), now: now), 'on Nov 20, 2025');
  });

  test('settings that chose the map dropped in 1.4.0 get a generated one', () {
    final old = {...defaultSettings().toJson(), 'level': 3, 'map': {'kind': 'classic', 'size': 'medium', 'water': 'high'}};
    final settings = Settings.fromJson(jsonDecode(jsonEncode(old)) as Map<String, dynamic>);
    expect(settings.map.toJson(), {'kind': 'random', 'size': 'medium', 'water': 'high'});
    expect(createGame(settings, [for (var i = 0; i < 2; i++) PlayerSetup(colors[i].name, i, true)]).map.name, 'Random');
  });
}
