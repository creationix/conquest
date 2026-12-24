// Saved lobby (players and settings) and saved games. Every game saves itself
// after each move, so it survives the TV going to sleep or the app being
// closed. Every game is kept, under a name made up from its map until the
// players rename it, until it is finished or deleted.

import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/names.dart';
import '../engine/rng.dart';
import '../engine/rules.dart';
import '../engine/types.dart';
import '../net/room.dart';
import '../platform/platform.dart' show legacyValue, pageSharing, keepPageSharing, installChannel;

class Lobby {
  Settings settings;

  /// One slot per color: null when that lord is not playing.
  List<PlayerSetup?> slots;
  Lobby(this.settings, this.slots);

  List<PlayerSetup> get players => [for (final p in slots) ?p];

  static Lobby fresh() => Lobby(defaultSettings(), [
    for (var i = 0; i < colors.length; i++)
      i == 0 ? PlayerSetup('Red', 0, false) : (i < 3 ? PlayerSetup(colors[i].name, i, true, personality: Personality.builder) : null),
  ]);

  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'slots': [for (final p in slots) p?.toJson()],
  };
  factory Lobby.fromJson(Map<String, dynamic> j) {
    final settings = Settings.fromJson(j['settings'] as Map<String, dynamic>)..seed = randomSeed();
    final slots = [for (final p in j['slots'] as List) p == null ? null : PlayerSetup.fromJson(p as Map<String, dynamic>)];
    return Lobby(settings, slots);
  }
}

class Store {
  static SharedPreferences? _prefs;
  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _migrate();
      _addSettings();
      if (kIsWeb) await importBrowserGames(legacyValue);
    } catch (_) {
      // Without storage the game still runs; it just isn't saved.
    }
  }

  /// Both clients wrote v1 game states. Keep the originals intact, preserve
  /// Flutter saves, and don't bring back a game the player later deletes.
  static Future<void> importBrowserGames(String? Function(String) read) async {
    final prefs = _prefs!;
    if (prefs.getBool('importedBrowserGames') == true) return;
    final raw = read('conquest-games');
    final entries = raw == null ? [] : jsonDecode(raw) as List;
    final all = games();
    for (final entry in entries) {
      final SavedGame game;
      final GameState state;
      try {
        game = SavedGame.fromJson(entry as Map<String, dynamic>);
        final data = jsonDecode(read('conquest-game:${game.id}')!) as Map<String, dynamic>;
        if (data['v'] != 1) continue;
        state = GameState.fromJson(data);
        if (state.phase == 'over') continue;
      } catch (_) {
        continue; // One broken or missing save must not hide the others.
      }
      final id = 'web-${game.id}';
      if (all.any((g) => g.id == id)) continue;
      if (!await prefs.setString('game:$id', jsonEncode(state.toJson()))) return;
      all.add(SavedGame(id: id, name: game.name, played: game.played, year: state.year, humans: game.humans, level: state.settings.level, citiesToWin: state.settings.citiesToWin));
      if (!await prefs.setString('games', jsonEncode(all.map((g) => g.toJson()).toList()))) return;
    }
    await prefs.setBool('importedBrowserGames', true);
  }

  static Lobby loadLobby() {
    try {
      final raw = _prefs?.getString('lobby');
      if (raw != null) {
        final l = Lobby.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (l.players.length >= 2 && l.slots.length == colors.length) return l;
      }
    } catch (_) {}
    return Lobby.fresh();
  }

  static void saveLobby(Lobby l) => _prefs?.setString('lobby', jsonEncode(l.toJson()));

  /// Saved games, most recently played first.
  static List<SavedGame> games() {
    try {
      final raw = _prefs?.getString('games');
      if (raw == null) return [];
      return [for (final g in jsonDecode(raw) as List) SavedGame.fromJson(g as Map<String, dynamic>)]..sort((a, b) => b.played.compareTo(a.played));
    } catch (_) {
      return [];
    }
  }

  static void _setGames(List<SavedGame> games) => _prefs?.setString('games', jsonEncode([for (final g in games) g.toJson()]));

  static GameState? loadGame(String id) {
    try {
      final raw = _prefs?.getString('game:$id');
      if (raw == null) return null;
      final s = GameState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return s.phase == 'over' ? null : s;
    } catch (_) {
      return null;
    }
  }

  /// Keeps a new game alongside the others.
  static String newGame(GameState s) {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    saveGame(id, s);
    return id;
  }

  /// Saves a game's latest state; a finished game is let go.
  static void saveGame(String id, GameState s) {
    if (s.phase == 'over') return deleteGame(id);
    final all = games();
    final old = all.where((g) => g.id == id).firstOrNull;
    final taken = {
      for (final g in all)
        if (g.id != id) g.name,
    };
    final g = SavedGame(
      id: id,
      name: old?.name ?? autoName(s, taken),
      played: DateTime.now().millisecondsSinceEpoch,
      year: s.year,
      level: s.settings.level,
      citiesToWin: s.settings.citiesToWin,
      humans: [
        for (final p in s.players)
          if (!p.ai) p.color,
      ],
    );
    _prefs?.setString('game:$id', jsonEncode(s.toJson()));
    _setGames([g, ...all.where((g) => g.id != id)]);
  }

  /// Renames a game; a blank name leaves it as it was.
  static void renameGame(String id, String name) {
    final all = games();
    for (final g in all) {
      if (g.id == id && name.trim().isNotEmpty) g.name = name.trim();
    }
    _setGames(all);
  }

  /// Another made-up name for a game, from the first [autoName] variant after
  /// [after] whose name no other game has and isn't [current].
  static (String, int) suggestName(String id, String current, int after) {
    final s = loadGame(id);
    if (s == null) return (current, after);
    final taken = {
      current,
      for (final g in games())
        if (g.id != id) g.name,
    };
    for (var v = after + 1; v <= after + 50; v++) {
      final name = autoName(s, {}, variant: v);
      if (!taken.contains(name)) return (name, v);
    }
    return (current, after);
  }

  static void deleteGame(String id) {
    _prefs?.remove('game:$id');
    dropPlay(id);
    _setGames(games().where((g) => g.id != id).toList());
  }

  /// Games saved before the list showed their level and goal get them from
  /// the game itself.
  static void _addSettings() {
    final all = games();
    if (all.every((g) => g.level != null)) return;
    for (final g in all.where((g) => g.level == null)) {
      final s = loadGame(g.id);
      g.level = s?.settings.level;
      g.citiesToWin = s?.settings.citiesToWin;
    }
    _setGames(all);
  }

  /// The single game saved before there was a list joins the list.
  static void _migrate() {
    final raw = _prefs?.getString('game');
    if (raw == null) return;
    try {
      final s = GameState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (s.phase != 'over') newGame(s);
    } catch (_) {}
    _prefs?.remove('game');
  }

  /// Whether a mouse's hover counts (off: the mouse acts like a finger).
  static bool get hover => _prefs?.getBool('hover') ?? true;
  static set hover(bool v) => _prefs?.setBool('hover', v);

  /// This device's id in the online game with this [code]: made for that game
  /// and kept only to come back to it, so it can't follow anyone from one game
  /// to the next. A new one for any other game.
  static String deviceIdIn(String? code) {
    final kept = _prefs?.getString('deviceIn')?.split(' ');
    if (code != null && kept != null && kept.length == 2 && kept[0] == code) return kept[1];
    // Before 1.4.0 a device had one id for good: used only to finish the game it's in.
    final old = _prefs?.getString('deviceId');
    if (code != null && old != null && onlineGame?.room.code == code) return old;
    final r = Random.secure();
    return String.fromCharCodes([for (var i = 0; i < 12; i++) 'abcdefghijkmnpqrstuvwxyz23456789'.codeUnitAt(r.nextInt(32))]);
  }

  static void keepDeviceId(String code, String id) {
    _prefs?.setString('deviceIn', '$code $id');
    _prefs?.remove('deviceId');
  }

  /// What a device can be called in online games. The others see it, so it's
  /// picked and never typed: a child could type who they are.
  static const deviceNames = [
    'TV', 'Phone', 'Tablet', 'iPhone', 'iPad', 'Mac', 'Computer', 'Browser', //
    'Badger', 'Bear', 'Dragon', 'Falcon', 'Fox', 'Lion', 'Otter', 'Raven', 'Stag', 'Wolf',
  ];

  static String get deviceName {
    final kept = _prefs?.getString('deviceName');
    if (deviceNames.contains(kept)) return kept!;
    return kIsWeb
        ? 'Browser'
        : Platform.isIOS
        ? 'iPad'
        : Platform.isMacOS
        ? 'Mac'
        : 'TV';
  }

  static set deviceName(String v) => _prefs?.setString('deviceName', v);

  /// The online game this device is in, or was last in.
  static OnlineGame? get onlineGame {
    try {
      final raw = _prefs?.getString('onlineGame');
      return raw == null ? null : OnlineGame.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static set onlineGame(OnlineGame? g) => g == null ? _prefs?.remove('onlineGame') : _prefs?.setString('onlineGame', jsonEncode(g.toJson()));

  /// The last game code typed in, to offer again.
  static String get lastCode => _prefs?.getString('lastCode') ?? '';
  static set lastCode(String v) => _prefs?.setString('lastCode', v);

  /// How quickly computer lords move: 'slow', 'normal' or 'fast'.
  static String get speed => _prefs?.getString('speed') ?? 'normal';
  static set speed(String v) => _prefs?.setString('speed', v);

  /// Whether the player chose to share finished games with Tim (see
  /// play.dart): true, false, or null if they haven't chosen. The page keeps
  /// it where revision's own sharing.js does, so the two agree.
  static bool? get sharingChoice => kIsWeb ? pageSharing() : _prefs?.getBool('sharing');

  /// Whether to share now: their choice, or else on for the web page, which
  /// says so, and off for the apps, which share nothing before a yes.
  static bool get sharing => sharingChoice ?? kIsWeb;
  static set sharing(bool on) => kIsWeb ? keepPageSharing(on) : _prefs?.setBool('sharing', on);

  /// Where this copy came from: 'web', 'test' once a check proves this is a
  /// test build ([findChannel], as the app starts), or 'store'.
  static String channel = kIsWeb ? 'web' : 'store';
  static Future<String> Function() findChannel = installChannel;

  /// Whether to ask to share finished games: only a tester, only once.
  static bool get askToShare => channel == 'test' && sharingChoice == null;

  /// The record of a saved game's moves, as play.dart keeps it.
  static String? play(String id) => _prefs?.getString('play:$id');
  static void keepPlay(String id, String lines) => _prefs?.setString('play:$id', lines);
  static void dropPlay(String id) => _prefs?.remove('play:$id');
}

/// What the list of saved games shows about each, without loading it.
class SavedGame {
  final String id;
  String name;

  /// When it was last played, in milliseconds since 1970.
  final int played;
  final int year;

  /// The colors of the lords played by people.
  final List<int> humans;

  /// Its settings' level and goal (0 for Domination); null in a save made
  /// before they were kept here, until [Store.init] fills them in.
  int? level, citiesToWin;
  SavedGame({required this.id, required this.name, required this.played, required this.year, required this.humans, this.level, this.citiesToWin});

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'played': played, 'year': year, 'humans': humans, 'level': ?level, 'citiesToWin': ?citiesToWin};
  factory SavedGame.fromJson(Map<String, dynamic> j) => SavedGame(
    id: j['id'] as String,
    name: j['name'] as String,
    played: j['played'] as int,
    year: j['year'] as int,
    humans: List<int>.from(j['humans'] as List),
    level: j['level'] as int?,
    citiesToWin: j['citiesToWin'] as int?,
  );
}

const _templates = [
  'The Siege of {}',
  'Battle for {}',
  'The {} Campaign',
  'The Fall of {}',
  'Storm over {}',
  'The Road to {}',
  'Winter at {}',
  'The {} Gambit',
  'The Crown of {}',
  'The {} Uprising',
  'Banners over {}',
  'The Last Stand at {}',
];

/// A name for a game from one of its lands, preferring cities of the lords
/// played by people, then their lands, then any; not one of the [taken] names.
/// Each [variant] picks another template and land.
String autoName(GameState s, Set<String> taken, {int variant = 0}) {
  final names = territoryNames(hashSeed(s.settings.seed), s.territories.length);
  final human = {
    for (final p in s.players)
      if (!p.ai) p.id,
  };
  final t = s.territories;
  var lands = [
    for (var i = 0; i < t.length; i++)
      if (t[i].city && human.contains(t[i].owner)) i,
  ];
  if (lands.isEmpty) {
    lands = [
      for (var i = 0; i < t.length; i++)
        if (human.contains(t[i].owner)) i,
    ];
  }
  if (lands.isEmpty) {
    lands = [for (var i = 0; i < t.length; i++) i];
  }
  final h = hashSeed(variant == 0 ? s.settings.seed : '${s.settings.seed}#$variant');
  final base = _templates[h % _templates.length].replaceAll('{}', names[lands[(h ~/ _templates.length) % lands.length]]);
  var name = base;
  for (var n = 2; taken.contains(name); n++) {
    name = '$base ${const ['II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'].elementAtOrNull(n - 2) ?? n}';
  }
  return name;
}

/// An online game as this device last saw it.
class OnlineGame {
  final Room room;

  /// The saved game it is, on the device that put it online.
  final String? savedId;

  /// When it last changed, in ms.
  final int at;

  /// This device left it (its code is kept, to host it under again).
  final bool left;
  OnlineGame(this.room, this.savedId, this.at, {this.left = false});

  /// Still to go back into: not left, not over.
  bool get live => !left && room.game?.phase != 'over';

  Map<String, Object?> toJson() => {'room': room.toJson(), 'savedId': savedId, 'at': at, 'left': left};
  factory OnlineGame.fromJson(Map<String, dynamic> j) =>
      OnlineGame(Room.fromJson(j['room'] as Map<String, dynamic>), j['savedId'] as String?, j['at'] as int, left: j['left'] == true);
}
