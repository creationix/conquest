// A record of a game played on this device, move by move, sent to Tim when
// the game is finished: he balances the game and teaches the computer lords
// from how people really play (https://revision.studio/usage/telemetry.md).
//
// It is sent only while sharing is on ([Store.sharing]): the web page and
// test builds share until the player turns it off, and a build from an app
// store shares nothing until the player turns it on. It names nobody: the
// lords are colors, and its id is random and belongs to this one game.

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;

import '../engine/types.dart';
import '../platform/platform.dart';
import 'store.dart';

class Play {
  /// How the last press was made: 'touch', 'mouse', 'keyboard', 'remote' or
  /// 'gamepad'. Kept up to date by InputMode.
  static String how = 'remote';

  /// What sends a play: the network, or a test.
  static Future<(int, Object?)?> Function(Uri url, Object body) post = postJson;

  /// The most a record may hold, in characters: the server takes no more.
  static const limit = 200000;

  /// The saved game it records.
  final String gameId;

  /// A random id for this play alone.
  final String id;

  /// The game's settings and lords, then a line for each move, as JSON.
  String _lines;
  int _moves;
  bool _sent = false;
  final _since = Stopwatch()..start();

  Play._(this.gameId, this.id, this._lines, this._moves);

  /// The record of the game saved as [gameId], which is now at [s]: a new one
  /// for a new game, or the kept one if it has every move so far. A game begun
  /// before records were kept, or played on from elsewhere, has none.
  static Play? of(String gameId, GameState s) {
    if (s.version == 0) {
      final r = Random.secure();
      final id = String.fromCharCodes([for (var i = 0; i < 20; i++) 'abcdefghijkmnpqrstuvwxyz23456789'.codeUnitAt(r.nextInt(32))]);
      final start = {
        'id': id,
        'settings': s.settings.toJson(),
        'lords': [
          for (final p in s.players) {'color': p.color, 'ai': p.ai, 'skill': p.aiDepth, 'style': p.personality.name},
        ],
      };
      return Play._(gameId, id, jsonEncode(start), 0).._keep();
    }
    final kept = Store.play(gameId);
    if (kept == null) return null;
    try {
      final moves = '\n'.allMatches(kept).length;
      final id = (jsonDecode(kept.split('\n').first) as Map)['id'];
      if (moves == s.version && id is String) return Play._(gameId, id, kept, moves);
    } on Object {
      // A record that can't be read is no record.
    }
    Store.dropPlay(gameId);
    return null;
  }

  /// Whether it still has every move: one too long to send is let go.
  bool get whole => _lines.isNotEmpty;

  /// Its id, for a note about this game, if the game is shared: sent already,
  /// or to be once it is finished.
  String? get shared => _sent || (whole && Store.sharing) ? id : null;

  void _keep() => Store.keepPlay(gameId, _lines);

  /// Adds a move that was just made: the time since the last one (or since
  /// the game was opened) in milliseconds, how it was made ('computer' for a
  /// computer lord's), and the move itself.
  void add(Action action, String how) {
    if (!whole) return;
    _lines = '$_lines\n${jsonEncode([_since.elapsedMilliseconds, how, action.toJson()])}';
    _moves++;
    _since.reset();
    if (_lines.length > limit - 400) {
      _lines = '';
      return Store.dropPlay(gameId);
    }
    _keep();
  }

  /// All that is sent of a finished game: with its settings and its moves,
  /// the same build can play it again.
  String log(GameState end) {
    final lines = _lines.split('\n');
    final win = end.log.reversed.where((e) => e.event.kind == 'win').firstOrNull?.event;
    return jsonEncode({
      'v': 1,
      'app': kIsWeb ? 'web' : defaultTargetPlatform.name,
      ...jsonDecode(lines.first) as Map<String, dynamic>,
      'moves': [for (final line in lines.skip(1)) jsonDecode(line)],
      'result': {'winner': end.winner, 'reason': win?.s('reason'), 'year': end.year},
    });
  }

  /// The game is over: it is sent, if the player shares their games and it
  /// has every move, and let go either way. Never throws, and nothing waits
  /// for it: a play that can't be sent is lost.
  Future<void> finish(GameState end) async {
    Store.dropPlay(gameId);
    if (!whole || _moves != end.version || !Store.sharing) return;
    final body = {'id': id, 'build': buildLabel, 'channel': revisionChannel, 'log': log(end)};
    _lines = '';
    _sent = true;
    try {
      await post(revisionOrigin.resolve('/_revision/sql/submit-play'), body);
    } on Object {
      // Lost.
    }
  }
}
