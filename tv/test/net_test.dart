// Network games end to end, over the in-memory relay, with time run fast:
// joining, playing from several devices, devices dropping out, the host
// leaving, handing hosting over, and bringing a saved game back.

import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/net/net_game.dart';
import 'package:conquest_tv/net/relay.dart';
import 'package:conquest_tv/net/room.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

Setup setup() {
  final settings = defaultSettings()
    ..seed = 'NETPLAY'
    ..selection = 'deal'
    ..level = 2;
  return Setup(settings, [PlayerSetup('Dad', 1, false), PlayerSetup('Kid', 0, false), PlayerSetup('Bot', 2, true)]);
}

/// A game on several devices, in fake time.
class Table {
  final FakeAsync async;
  final relay = LocalRelay();
  final games = <String, NetGame>{};
  final errors = <String>[];
  Table(this.async);

  int now() => async.elapsed.inMilliseconds;
  void run([int ms = 50]) => async.elapse(Duration(milliseconds: ms));

  NetGame host(String id) {
    late NetGame g;
    NetGame.host(relay, id, id, setup(), now: now).then((x) => g = x);
    run();
    return games[id] = g..onError = errors.add;
  }

  NetGame join(String id, String code) {
    late NetGame g;
    NetGame.join(relay, id, id, code, now: now).then((x) => g = x);
    run();
    return games[id] = g..onError = errors.add;
  }

  /// Everyone sees the same room.
  void agree() {
    final rooms = {for (final g in games.values.where((g) => g.room != null && g.status == NetStatus.online)) jsonEncode(g.room!.toJson())};
    expect(rooms.length, 1, reason: 'devices disagree');
  }

  /// Each device moves for the lords it plays, as a person would, until [until].
  void play(bool Function(GameState g) until, {int steps = 400}) {
    for (var i = 0; i < steps; i++) {
      final hostGame = games.values.firstWhere((g) => g.isHost);
      final g = hostGame.room!.game!;
      if (until(g) || g.phase == 'over') return;
      for (final seat in actors(g)) {
        final holder = controllerOf(hostGame.room!, seat);
        final device = holder == null ? null : games[holder];
        if (device == null || !hostGame.room!.devices.any((d) => d.id == holder && d.online)) continue;
        final a = chooseAction(g, seat);
        if (a == null) continue; // The attacker may be waiting for another device to take a side.
        device.request(Intent.action(a));
        break;
      }
      run(1500);
    }
  }
}

void main() {
  test('three devices join by code, claim lords and play; the host plays the computer', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      expect(dad.code.length, 4);
      t.join('kid', dad.code);
      t.join('gma', dad.code);
      t.games['dad']!.request(const Intent.seat(0, 'me'));
      t.games['kid']!.request(const Intent.seat(1, 'me'));
      t.run();
      expect(dad.room!.devices.map((d) => d.id), ['dad', 'kid', 'gma']);
      dad.request(const Intent('start'));
      t.run();
      t.agree();
      expect(t.games['kid']!.room!.game, isNotNull);
      // Kid may not move Dad's lord.
      final g = dad.room!.game!;
      t.games['kid']!.request(Intent.action(Action('done', 0)));
      t.run();
      expect(t.errors, contains('You are not playing that lord'));
      expect(jsonEncode(dad.room!.game!.toJson()), jsonEncode(g.toJson()));
      // A few years go by, everyone moving their own lords and the host the computer's.
      t.play((g) => g.year >= 3);
      expect(dad.room!.game!.year, greaterThanOrEqualTo(3));
      t.agree();
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('a device that drops out is waited for, then played by the computer until it is back', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      dad.request(const Intent.seat(0, 'me'));
      kid.request(const Intent.seat(1, 'me'));
      t.run();
      dad.request(const Intent('start'));
      t.run();
      // Play until the game waits on Kid, then Kid's phone goes away.
      t.play((g) => actors(g).contains(1));
      final waiting = dad.room!.game!;
      expect(actors(waiting), contains(1));
      t.relay.drop(dad.code, kid.memberId!);
      t.games.remove('kid');
      t.run();
      expect(dad.room!.devices.firstWhere((d) => d.id == 'kid').online, isFalse);
      // Nothing is done for Kid at first (other lords may carry on)...
      int kidMoves() => dad.room!.game!.log.where((e) => e.event.data['player'] == 1).length;
      final before = kidMoves();
      t.run(10000);
      expect(kidMoves(), before);
      // ... then the computer plays for Kid, and the lord is still Kid's.
      t.run(20000);
      expect(kidMoves(), greaterThan(before));
      expect(dad.room!.seats[1], const Controller.device('kid'));
      // Kid comes back and carries on.
      t.join('kid', dad.code);
      t.run();
      expect(dad.room!.devices.firstWhere((d) => d.id == 'kid').online, isTrue);
      t.agree();
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('when the host goes away, the next device takes over and the game goes on', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      t.join('kid', dad.code);
      t.join('gma', dad.code);
      t.games['kid']!.request(const Intent.seat(1, 'me'));
      t.run();
      dad.request(const Intent('start'));
      t.run();
      t.play((g) => g.year >= 2);
      final before = dad.room!;
      // The host's tablet goes away.
      t.relay.drop(dad.code, dad.memberId!);
      dad.end();
      t.games.remove('dad');
      t.run();
      final kid = t.games['kid']!, gma = t.games['gma']!;
      expect(kid.isHost, isTrue, reason: 'first in line takes over at once');
      expect(gma.room!.host, 'kid');
      expect(kid.room!.epoch, greaterThan(before.epoch));
      expect(kid.room!.devices.firstWhere((d) => d.id == 'dad').online, isFalse);
      // Grandma's moves now go to Kid's device.
      gma.request(const Intent.seat(0, 'me'));
      t.run();
      expect(kid.room!.seats[0], const Controller.device('gma'));
      t.play((g) => g.year >= 3);
      expect(kid.room!.game!.year, greaterThanOrEqualTo(3));
      t.agree();
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('a device whose connection blips is shown away, then back; a host that blips stays host', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      t.run();
      bool online(String id) => dad.room!.devices.firstWhere((d) => d.id == id).online;
      t.relay.away(dad.code, kid.memberId!);
      t.run();
      expect(online('kid'), isFalse);
      t.relay.back(dad.code, kid.memberId!);
      t.run();
      expect(online('kid'), isTrue);
      // The host drops for a few seconds: everyone waits for it.
      t.relay.away(dad.code, dad.memberId!);
      t.run(6000);
      expect(kid.status, NetStatus.reconnecting);
      t.relay.back(dad.code, dad.memberId!);
      t.run(20000);
      expect(dad.isHost, isTrue);
      expect(kid.isHost, isFalse);
      expect(kid.status, NetStatus.online);
      kid.request(const Intent.seat(1, 'me'));
      t.run();
      expect(dad.room!.seats[1], const Controller.device('kid'));
      t.agree();
      dad.end();
      kid.end();
      t.run(1000);
    });
  });

  test('a host away too long is replaced, and follows the new host when it is back', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      t.run();
      t.relay.away(dad.code, dad.memberId!);
      t.run(const NetTimes().hostAwayGrace + 1000);
      expect(kid.isHost, isTrue);
      t.relay.back(dad.code, dad.memberId!);
      t.run();
      expect(dad.isHost, isFalse);
      expect(kid.room!.devices.firstWhere((d) => d.id == 'dad').online, isTrue);
      dad.request(const Intent.seat(0, 'me'));
      t.run();
      expect(kid.room!.seats[0], const Controller.device('dad'));
      t.agree();
      dad.end();
      kid.end();
      t.run(1000);
    });
  });

  test('when the server restarts and forgets the room, everyone puts it back under its code', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      final gma = t.join('gma', dad.code);
      kid.request(const Intent.seat(1, 'me'));
      t.run();
      dad.request(const Intent('start'));
      t.run();
      t.play((g) => g.year >= 2);
      final code = dad.code;
      t.relay.restart();
      t.run(30000);
      expect([dad.status, kid.status, gma.status], everyElement(NetStatus.online));
      expect(dad.isHost, isTrue);
      expect(kid.code, code);
      expect(dad.room!.devices.where((d) => d.online).map((d) => d.id).toSet(), {'dad', 'kid', 'gma'});
      expect(dad.room!.seats[1], const Controller.device('kid'));
      t.play((g) => g.year >= 3);
      expect(dad.room!.game!.year, greaterThanOrEqualTo(3));
      t.agree();
      expect(t.errors, isEmpty);
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('when the server restarts and the host is gone too, the next in line reopens the room', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      t.run();
      dad.end();
      t.games.remove('dad');
      t.relay.restart();
      t.run(5000);
      expect(kid.status, NetStatus.reconnecting, reason: 'waits for the host first');
      t.run(30000);
      expect(kid.isHost, isTrue);
      expect(kid.status, NetStatus.online);
      final gma = t.join('gma', kid.code);
      t.run();
      expect(gma.room!.host, 'kid');
      t.agree();
      kid.end();
      gma.end();
      t.run(1000);
    });
  });

  test('hosting can be handed over, and a host that leaves hands it on', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      final gma = t.join('gma', dad.code);
      dad.request(const Intent('start'));
      t.run();
      dad.request(const Intent('handoff', to: 'gma'));
      t.run();
      expect(gma.isHost, isTrue);
      expect(dad.isHost, isFalse);
      t.agree();
      // Dad can still play: his requests go to Grandma's device.
      dad.request(const Intent.seat(2, 'me'));
      t.run();
      expect(gma.room!.seats[2], const Controller.device('dad'));
      // Grandma leaves: hosting goes to the next device, her lords to the computer.
      gma.leave();
      t.games.remove('gma');
      t.run(1000);
      expect(dad.isHost || kid.isHost, isTrue);
      t.agree();
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('a saved game comes back under its code, and others rejoin it', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      kid.request(const Intent.seat(1, 'me'));
      t.run();
      dad.request(const Intent('start'));
      t.run();
      t.play((g) => g.year >= 2);
      Room? kidSave;
      kid.onSave = (r) => kidSave = r;
      t.play((g) => g.year >= 3);
      final code = dad.code;
      // Everyone puts the game away.
      dad.end();
      kid.end();
      t.games.clear();
      t.run(1000);
      // The next day Kid opens it first, and hosts it under the same code.
      late NetGame back;
      NetGame.resume(t.relay, 'kid', 'kid', kidSave!, now: t.now).then((g) => back = g);
      t.run();
      t.games['kid'] = back;
      expect(back.isHost, isTrue);
      expect(back.code, code);
      expect(back.room!.game!.year, kidSave!.game!.year);
      // Dad opens his copy and joins Kid's.
      late NetGame dad2;
      NetGame.resume(t.relay, 'dad', 'dad', kidSave!, now: t.now).then((g) => dad2 = g);
      t.run();
      t.games['dad'] = dad2;
      expect(dad2.isHost, isFalse);
      expect(dad2.status, NetStatus.online);
      t.agree();
      for (final x in t.games.values) {
        x.end();
      }
      t.run(1000);
    });
  });

  test('a host shows its game nearby, and it goes from the list when the room closes', () {
    fakeAsync((async) {
      final t = Table(async);
      final seen = <List<NearbyRoom>>[];
      final look = t.relay.nearby().listen(seen.add);
      t.run();
      expect(seen.last, isEmpty);
      final dad = t.host('dad');
      // Not before there is a game to show.
      expect(seen.last, isEmpty);
      dad.request(const Intent('start'));
      t.run();
      expect(seen.last.single.code, dad.code);
      expect(seen.last.single.info['app'], 'conquest');
      expect(seen.last.single.info['host'], 'dad');
      expect(seen.last.single.info['lords'], ['Dad', 'Kid', 'Bot']);
      // Renaming the host changes what the list says.
      dad.rename('Big TV');
      t.run();
      expect(seen.last.single.info['host'], 'Big TV');
      expect(device(dad.room!, 'dad')!.name, 'Big TV');
      dad.end();
      t.run(1000);
      expect(seen.last, isEmpty);
      look.cancel();
    });
  });

  test('a device that renames itself is shown by its new name', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      kid.rename('Mom’s iPad');
      t.run();
      expect(device(dad.room!, 'kid')!.name, 'Mom’s iPad');
      t.agree();
      for (final g in t.games.values) {
        g.end();
      }
      t.run(1000);
    });
  });

  test('after the app closes, a device goes back into the game: joining it, or reopening it if it hosted', () {
    fakeAsync((async) {
      final t = Table(async);
      final dad = t.host('dad');
      final kid = t.join('kid', dad.code);
      kid.request(const Intent.seat(1, 'me'));
      t.run();
      dad.request(const Intent('start'));
      t.run();
      t.play((g) => g.year >= 2);
      final saved = kid.room!;
      // Kid's app is closed; it opens again and goes back in while Dad still hosts.
      kid.end();
      t.run(1000);
      late NetGame kid2;
      NetGame.rejoin(t.relay, 'kid', 'kid', saved, now: t.now).then((g) => kid2 = g);
      t.run();
      t.games['kid'] = kid2;
      expect(kid2.isHost, isFalse);
      expect(kid2.status, NetStatus.online);
      expect(controllerOf(kid2.room!, 1), 'kid');
      t.agree();
      // Everything closes (the TV is switched off). Kid can't bring it back alone…
      final hostSaved = dad.room!;
      dad.end();
      kid2.end();
      t.games.clear();
      t.run(1000);
      Object? refused;
      NetGame.rejoin(t.relay, 'kid', 'kid', kid2.room!, now: t.now).catchError((Object e) {
        refused = e;
        return dad;
      });
      t.run();
      expect(refused, isA<RelayError>().having((e) => e.reason, 'reason', 'no-room'));
      // …but the host reopens it under its code, with the others away until they're back.
      late NetGame dad2;
      NetGame.rejoin(t.relay, 'dad', 'dad', hostSaved, now: t.now).then((g) => dad2 = g);
      t.run();
      t.games['dad'] = dad2;
      expect(dad2.isHost, isTrue);
      expect(dad2.code, hostSaved.code);
      expect(isOnline(dad2.room!, 'kid'), isFalse);
      late NetGame kid3;
      NetGame.rejoin(t.relay, 'kid', 'kid', kid2.room!, now: t.now).then((g) => kid3 = g);
      t.run();
      t.games['kid'] = kid3;
      expect(isOnline(dad2.room!, 'kid'), isTrue);
      t.agree();
      for (final g in t.games.values) {
        g.end();
      }
      t.run(1000);
    });
  });

  test('a game put online again keeps its code when it is free', () {
    fakeAsync((async) {
      final t = Table(async);
      final game = createGame(setup().settings, setup().players);
      late NetGame first;
      NetGame.hostGame(t.relay, 'tv', 'TV', game, now: t.now).then((g) => first = g);
      t.run();
      final code = first.code;
      first.end();
      t.run(1000);
      late NetGame again;
      NetGame.hostGame(t.relay, 'tv', 'TV', game, code: code, now: t.now).then((g) => again = g);
      t.run();
      expect(again.code, code);
      // Taken by another game meanwhile: a new code.
      late NetGame other;
      NetGame.hostGame(t.relay, 'tv', 'TV', game, code: code, now: t.now).then((g) => other = g);
      t.run();
      expect(other.code, isNot(code));
      again.end();
      other.end();
      t.run(1000);
    });
  });
}
