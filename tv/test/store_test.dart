// Saved games: the old single save carries over, there is at most one unsaved
// game, names are kept and never repeated, and a finished game is let go.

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
        for (final id in ['missing', 'old']) SavedGame(id: id, name: 'Family', named: false, played: 123, year: 1, humans: [0]).toJson(),
      ]),
      'conquest-game:old': File('test/browser_save.json').readAsStringSync(),
    };
    await Store.importBrowserGames((k) => source[k]);
    expect(Store.unsaved!.id, current);
    expect(Store.games().last.name, 'Family');
    expect(Store.loadGame('web-old')!.settings.seed, 'ALPHA1');
    Store.deleteGame('web-old');
    await Store.importBrowserGames((k) => source[k]);
    expect(Store.games().single.id, current);
  });

  test('the game saved before there was a list becomes the unsaved game', () async {
    final old = game('family');
    SharedPreferences.setMockInitialValues({'game': jsonEncode(old.toJson())});
    await Store.init();
    final games = Store.games();
    expect(games, hasLength(1));
    expect(games.single.named, isFalse);
    expect(games.single.humans, [0, 1]);
    expect(Store.loadGame(games.single.id)!.settings.seed, 'family');
    // Done once: the old key is gone.
    await Store.init();
    expect(Store.games(), hasLength(1));
  });

  test('a new game replaces the unsaved one, never a named one', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final a = Store.newGame(game('a'));
    Store.nameGame(a, 'Family night');
    final b = Store.newGame(game('b', people: 1));
    expect(Store.unsaved!.id, b);
    final c = Store.newGame(game('c'));
    expect([for (final g in Store.games()) g.id]..sort(), ([a, c]..sort()));
    expect(Store.games().firstWhere((g) => g.id == a).name, 'Family night');
    // Playing on keeps its name and moves it to the top.
    Store.saveGame(a, game('a'));
    expect(Store.games().first.id, a);
    expect(Store.games().first.name, 'Family night');
    expect(Store.unsaved!.id, c);
  });

  test('suggested names are not repeated', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final a = Store.newGame(game('same'));
    Store.nameGame(a, Store.games().single.name);
    Store.newGame(game('same'));
    final names = [for (final g in Store.games()) g.name];
    expect(names.toSet(), hasLength(2));
    expect(names.any((n) => n.endsWith(' II')), isTrue);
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
}
