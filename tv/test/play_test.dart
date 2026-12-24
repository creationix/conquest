// The record of a game (lib/ui/play.dart): it has every move, plays again to
// the same end, is kept with the saved game, and is sent only while the
// player shares their games.

import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/platform/platform.dart' show installChannel;
import 'package:conquest_tv/ui/play.dart';
import 'package:conquest_tv/ui/store.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A game the computer plays to its end, recorded as a session records it.
(Play, GameState) played(Settings settings, int lords, {String id = 'g1', int stopAt = 1 << 30}) {
  var s = createGame(settings, [for (var i = 0; i < lords; i++) PlayerSetup(colors[i].name, i, true)]);
  final play = Play.of(id, s)!;
  for (var i = 0; i < 20000 && s.phase != 'over' && s.version < stopAt; i++) {
    final next = nextAi(s);
    if (next == null) break;
    play.add(next.action, 'computer');
    s = next.after;
  }
  return (play, s);
}

void main() {
  final sent = <(Uri, Map<String, dynamic>)>[];
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    sent.clear();
    Play.post = (url, body) async {
      sent.add((url, body as Map<String, dynamic>));
      return (200, null);
    };
  });

  test('a finished game plays again from its record, and fits what the server takes', () {
    for (final (settings, lords) in [
      (Settings(level: 1, selection: 'deal', seed: 'PLAY01', map: MapChoice(size: 'small')), 2),
      (Settings(level: 2, seed: 'PLAY02'), 3),
      (Settings(level: 4, citiesToWin: 0, seed: 'PLAY03', map: MapChoice(size: 'large')), 7),
      (Settings(level: 4, citiesToWin: 5, chance: 'low', seed: 'PLAY04', map: MapChoice(size: 'large', water: 'high')), 7),
    ]) {
      final (play, end) = played(settings, lords);
      expect(end.phase, 'over', reason: settings.seed);
      final text = play.log(end);
      final log = jsonDecode(text) as Map<String, dynamic>;
      final moves = log['moves'] as List;
      printOnFailure('${settings.seed}: ${moves.length} moves, ${text.length} characters');
      expect(play.whole, isTrue, reason: '${settings.seed} is too long to send: ${moves.length} moves');
      expect(text.length, lessThan(Play.limit));
      expect(moves.length, end.version);
      expect(log['result'], {'winner': end.winner, 'reason': isA<String>(), 'year': end.year});

      // Its settings and lords set the same game up, and its moves play it out.
      var s = createGame(Settings.fromJson(log['settings'] as Map<String, dynamic>), [
        for (final l in (log['lords'] as List).cast<Map<String, dynamic>>())
          PlayerSetup(
            colors[l['color'] as int].name,
            l['color'] as int,
            l['ai'] as bool,
            aiDepth: l['skill'] as int,
            personality: Personality.values.byName(l['style'] as String),
          ),
      ]);
      for (final [_, how, action] in moves.cast<List>()) {
        expect(how, 'computer');
        s = apply(s, Action.fromJson(action as Map<String, dynamic>));
      }
      expect(jsonEncode(s.toJson()), jsonEncode(end.toJson()), reason: settings.seed);
      // Nobody is named: the lords are colors.
      expect(text, isNot(contains('"name"')));
    }
  });

  test('the record is kept with the saved game, and goes when the game does', () {
    final settings = Settings(level: 1, selection: 'deal', seed: 'PLAY05', map: MapChoice(size: 'small'));
    final (play, s) = played(settings, 2, stopAt: 12);
    expect(s.phase, isNot('over'));
    expect(s.version, 12);

    // Opened again later, it carries on under the same id.
    final again = Play.of('g1', s)!;
    expect(again.id, play.id);
    final next = nextAi(s)!;
    again.add(next.action, 'touch');
    expect((jsonDecode(again.log(next.after)) as Map)['moves'], hasLength(13));
    expect(((jsonDecode(again.log(next.after)) as Map)['moves'] as List).last[1], 'touch');

    // A record missing a move (the game was played on elsewhere) is no record.
    expect(Play.of('g1', nextAi(next.after)!.after), isNull);
    expect(Store.play('g1'), isNull);

    // A game begun before records were kept has none, and a deleted game's goes.
    expect(Play.of('old', s), isNull);
    played(settings, 2, id: 'g2', stopAt: 5);
    expect(Store.play('g2'), isNotNull);
    Store.deleteGame('g2');
    expect(Store.play('g2'), isNull);
  });

  test('a finished game is sent once while sharing is on, and never while it is off', () async {
    final settings = Settings(level: 1, selection: 'deal', seed: 'PLAY06', map: MapChoice(size: 'small'));

    // An app shares nothing before a yes, a test build included.
    Store.channel = 'test';
    expect(Store.sharingChoice, isNull);
    expect(Store.sharing, isFalse);
    Store.sharing = true;
    final (play, end) = played(settings, 2);
    expect(play.shared, play.id);
    await play.finish(end);
    await play.finish(end);
    expect(sent, hasLength(1));
    final (url, body) = sent.single;
    expect(url.path, '/_revision/sql/submit-play');
    expect(body.keys, ['id', 'build', 'channel', 'log']);
    expect(body['id'], play.id);
    expect(body['id'], hasLength(20));
    expect(body['channel'], 'test');
    expect((jsonDecode(body['log'] as String) as Map)['v'], 1);
    expect(play.shared, play.id, reason: 'a note about it can still name it');
    expect(Store.play('g1'), isNull);

    Store.sharing = false;
    expect(Store.sharingChoice, isFalse);
    final (off, over) = played(settings, 2, id: 'g3');
    expect(off.shared, isNull);
    await off.finish(over);
    expect(sent, hasLength(1));
    expect(Store.play('g3'), isNull);

    Store.sharing = true;
    expect(Store.sharing, isTrue);
  });

  test('a test build is one only when a check proves it', () async {
    Future<String> on(TargetPlatform platform, String? list, [String build = '321']) =>
        installChannel(debug: false, platform: platform, build: build, get: (_) async => list);
    expect(await on(TargetPlatform.android, '{"builds":[320,321]}'), 'test');
    for (final list in ['{"builds":[320]}', '{}', 'not json', null]) {
      expect(await on(TargetPlatform.android, list), 'store', reason: '$list');
    }
    expect(await on(TargetPlatform.android, '{"builds":[321]}', ''), 'store');
    expect(await on(TargetPlatform.iOS, null), 'store', reason: 'no answer from the system');
    expect(await on(TargetPlatform.macOS, null), 'store');
  });

  test('a device has a new id in each online game, and a name from the list', () {
    final id = Store.deviceIdIn('ABCD');
    expect(id, hasLength(12));
    Store.keepDeviceId('ABCD', id);
    expect(Store.deviceIdIn('ABCD'), id, reason: 'to come back to it');
    expect(Store.deviceIdIn('WXYZ'), isNot(id));
    expect(Store.deviceIdIn(null), isNot(id));
    Store.deviceName = 'Otter';
    expect(Store.deviceName, 'Otter');
    Store.deviceName = "Sam's iPad"; // typed in an earlier version
    expect(Store.deviceNames, contains(Store.deviceName));
  });
}
