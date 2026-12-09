// A port of tests/room.test.ts: the room's rules, as the web game has them.

import 'dart:convert';

import 'package:conquest_tv/engine/ai.dart';
import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/net/room.dart';
import 'package:flutter_test/flutter_test.dart';

Setup lobby() {
  final settings = defaultSettings()
    ..seed = 'ROOM'
    ..selection = 'deal'
    ..level = 2;
  return Setup(settings, [PlayerSetup('Dad', 1, false), PlayerSetup('Kid', 0, false), PlayerSetup('Bot', 2, true)]);
}

Room started() {
  var r = createRoom('ABCD', Device('host', 'iPad', true), lobby());
  r = presence(r, 'kid', "Kid's phone", true);
  r = reduce(r, 'host', const Intent.seat(0, 'me'));
  r = reduce(r, 'kid', const Intent.seat(1, 'me'));
  return reduce(r, 'host', const Intent('start'));
}

void refuses(Object? Function() fn, [Pattern? msg]) {
  expect(fn, throwsA(isA<RoomError>().having((e) => e.message, 'message', msg == null ? anything : contains(msg))));
}

void main() {
  test('only the host changes the setup and starts', () {
    final r = presence(createRoom('ABCD', Device('host', 'iPad', true), lobby()), 'kid', 'phone', true);
    refuses(() => reduce(r, 'kid', Intent('setup', lobby: lobby())), 'host');
    refuses(() => reduce(r, 'kid', const Intent('start')), 'host');
    final s = reduce(r, 'host', const Intent('start'));
    expect(s.game, isNotNull);
    // Unclaimed people seats go to the host's device; the computer keeps its seat.
    expect(s.seats, [const Controller.device('host'), const Controller.device('host'), const Controller.computer()]);
  });

  test('devices only move their own lords', () {
    final r = started();
    final kidMove = actors(r.game!).contains(1) ? chooseAction(r.game!, 1) : null;
    refuses(() => reduce(r, 'host', const Intent.action(Action('done', 1))), 'not playing');
    if (kidMove != null) expect(reduce(r, 'kid', Intent.action(kidMove)).game, isNotNull);
  });

  test('a newcomer can take a computer lord or an offline lord, not an active one', () {
    var r = presence(started(), 'gma', "Grandma's laptop", true);
    refuses(() => reduce(r, 'gma', const Intent.seat(1, 'me')), 'Someone else');
    final took = reduce(r, 'gma', const Intent.seat(2, 'me'));
    expect(took.seats[2], const Controller.device('gma'));
    expect(took.game!.players[2].ai, isFalse, reason: 'engine flag follows the seat');
    r = presence(r, 'kid', null, false);
    expect(unattended(r, 1), isTrue);
    expect(reduce(r, 'gma', const Intent.seat(1, 'me')).seats[1], const Controller.device('gma'));
  });

  test('the host can hand lords to the computer and remove devices', () {
    var r = reduce(started(), 'host', const Intent.seat(1, 'computer'));
    expect(r.game!.players[1].ai, isTrue);
    r = reduce(r, 'kid', const Intent.seat(1, 'me')); // kid takes it back (it is computer now)
    r = reduce(r, 'host', const Intent('kick', device: 'kid'));
    expect(r.devices.any((d) => d.id == 'kid'), isFalse);
    expect(r.seats[1], const Controller.computer());
    refuses(() => reduce(r, 'kid', const Intent.seat(0, 'computer')), 'host');
  });

  test('leaving hands your lords to the computer', () {
    final r = reduce(started(), 'kid', const Intent('leave'));
    expect(r.seats[1], const Controller.computer());
    expect(r.devices.firstWhere((d) => d.id == 'kid').online, isFalse);
  });

  test('handoff and takeover change the host and bump the epoch', () {
    final r = started();
    refuses(() => reduce(r, 'kid', const Intent('handoff', to: 'kid')), 'host');
    final h = reduce(r, 'host', const Intent('handoff', to: 'kid'));
    expect(h.host, 'kid');
    expect(newer(r, h), isTrue);
    expect(succession(r), ['kid']);
    final t = takeOver(r, 'kid');
    expect(t.host, 'kid');
    expect(t.devices.firstWhere((d) => d.id == 'host').online, isFalse, reason: 'old host marked offline');
    expect(t.epoch, greaterThan(r.epoch));
  });

  test('autopilot plays computer lords at once and offline lords after the grace period', () {
    var r = started();
    // Find whoever the game waits on and make their device go offline.
    final seat = actors(r.game!).first;
    final holder = r.seats[seat];
    if (holder.kind == 'device') r = presence(r, holder.id!, null, false);
    final since = {seat: 1000};
    expect(automaticSeats(r, since, 2000, 25000).contains(seat), holder.kind == 'computer');
    expect(automaticSeats(r, since, 1000 + 25000, 25000).contains(seat), isTrue);
  });

  test('a room and every kind of action go through JSON unchanged', () {
    var r = started();
    // Play a while with the computer's moves, sending each as JSON.
    for (var i = 0; i < 300 && r.game!.phase != 'over'; i++) {
      final seat = actors(r.game!).first;
      final a = chooseAction(r.game!, seat);
      if (a == null) break;
      final sent = Action.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
      expect(jsonEncode(sent.toJson()), jsonEncode(a.toJson()));
      final res = tryApply(r.game!, sent);
      expect(res.error, isNull, reason: '$a');
      r.game = res.state;
    }
    final back = Room.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
    expect(jsonEncode(back.toJson()), jsonEncode(r.toJson()));
    // The web game's shapes.
    expect(const Action('moveStockpile', 0, territory: 4).toJson(), {'type': 'moveStockpile', 'player': 0, 'to': 4});
    expect(Action.fromJson({'type': 'offer', 'player': 0, 'to': 2, 'give': Stock(1, 0, 0, 0).toJson(), 'get': Stock(0, 1, 0, 0).toJson()}).to, [2]);
  });
}
