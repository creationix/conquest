// Against revision's real rooms server (so not part of `flutter test`):
//   flutter test tool/room_live_test.dart
// Creating and joining by code, messages, a dropped connection resuming, and
// a network game set up between two devices, and a room shown nearby.
// Games here aren't shown nearby, except one marked as a test.

import 'dart:async';
import 'dart:io';

import 'package:conquest_tv/engine/rules.dart';
import 'package:conquest_tv/engine/types.dart';
import 'package:conquest_tv/net/net_game.dart';
import 'package:conquest_tv/net/relay.dart';
import 'package:conquest_tv/net/room.dart';
import 'package:conquest_tv/net/ws_relay.dart';
import 'package:conquest_tv/ui/net_session.dart';
import 'package:flutter_test/flutter_test.dart';

final relay = WsRelay.conquest;

/// The next event on [r] that [want] accepts.
Future<T> next<T extends RelayEvent>(RelayRoom r, [bool Function(T e)? want]) =>
    r.events.where((e) => e is T && (want?.call(e) ?? true)).cast<T>().first.timeout(const Duration(seconds: 10));

Future<void> until(bool Function() ok, {int seconds = 10}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  // Widget tests stub out the network; these talk to the real server.
  setUpAll(() => HttpOverrides.global = null);

  test('create, join by a lowercase code, send, and resume after a drop', () async {
    final a = await relay.create();
    expect(a.code, matches(RegExp('^[$codeLetters]{4}\$')));
    final joined = next<RelayJoin>(a);
    final b = await relay.join(a.code.toLowerCase());
    expect((await joined).id, b.id);
    expect(b.members.toSet(), {a.id, b.id});

    final got = next<RelayMessage>(b);
    a.send({'hi': 1}, to: b.id);
    final m = await got;
    expect(m.from, a.id);
    expect(m.data, {'hi': 1});
    final all = next<RelayMessage>(a);
    b.send(['to', 'everyone']);
    expect((await all).data, ['to', 'everyone']);

    // B's connection drops: A sees it away, then back as itself.
    final away = next<RelayAway>(a), back = next<RelayBack>(a);
    // ignore: invalid_use_of_visible_for_testing_member
    dropConnection(b);
    expect((await away).id, b.id);
    expect((await back).id, b.id);
    final after = next<RelayMessage>(a);
    b.send('still here');
    expect((await after).data, 'still here');

    final left = next<RelayLeave>(a);
    b.close();
    expect((await left).id, b.id);
    a.close();
  });

  test('a code in use is taken; a code nobody has is no room', () async {
    final a = await relay.create();
    await expectLater(relay.create(code: a.code), throwsA(isA<RelayError>().having((e) => e.reason, 'reason', 'taken')));
    a.close();
    await expectLater(relay.join('ZZZZZZZZ'), throwsA(isA<RelayError>().having((e) => e.reason, 'reason', 'no-room')));
  });

  test('two devices set up a network game', () async {
    final settings = defaultSettings()..selection = 'deal';
    final setup = Setup(settings, [PlayerSetup('Dad', 1, false), PlayerSetup('Kid', 0, false), PlayerSetup('Bot', 2, true)]);
    final dad = await NetGame.host(relay, 'dad-tv', 'Big TV', setup, nearby: false);
    final kid = await NetGame.join(relay, 'kid-ipad', 'iPad', dad.code, nearby: false);
    await until(() => kid.room != null && kid.status == NetStatus.online);
    kid.request(const Intent.seat(1, 'me'));
    await until(() => dad.room!.seats[1] == const Controller.device('kid-ipad'));
    dad.request(const Intent('start'));
    await until(() => kid.room?.game != null);
    expect(kid.room!.devices.map((d) => (d.id, d.online)), containsAll([('dad-tv', true), ('kid-ipad', true)]));
    kid.end();
    await until(() => !dad.room!.devices.firstWhere((d) => d.id == 'kid-ipad').online);
    dad.end();
  });

  test('a game in progress goes online; a lord the computer took over is taken back from an iPad', () async {
    final settings = defaultSettings()..selection = 'deal';
    // Mom (seat 1) handed her lord to the computer last night.
    var game = createGame(settings, [PlayerSetup('Dad', 0, false), PlayerSetup('Mom', 1, false), PlayerSetup('Kid', 2, false)]);
    game = tryApply(game, const Action('setAi', 1, ai: true)).state;
    expect(game.players[1].ai, isTrue);
    final tv = NetSession(await NetGame.hostGame(relay, 'tv', 'Big TV', game, nearby: false));
    expect([for (var i = 0; i < 3; i++) tv.controls(i)], [true, false, true]);
    final ipadNet = await NetGame.join(relay, 'moms-ipad', 'iPad', tv.onlineCode!, nearby: false);
    await until(() => ipadNet.room?.game != null);
    final ipad = NetSession(ipadNet);
    ipad.take(1);
    await until(() => tv.controls(1) == false && ipad.controls(1) && !tv.state.players[1].ai && !ipad.state.players[1].ai);
    expect(tv.playedBy(1), 'iPad');
    expect(ipad.playedBy(0), 'Big TV');
    expect([ipad.controls(0), ipad.controls(2)], [false, false]);
    // The iPad can't take Dad's lord while the TV is there.
    ipad.take(0);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(tv.controls(0), isTrue);
    // Mom leaves: her lord goes back to the computer.
    ipadNet.leave();
    await until(() => tv.state.players[1].ai);
    tv.net.end();
    tv.close();
    ipad.close();
  });

  test('a room announced here is listed nearby, and leaves the list when it closes', () async {
    final near = await nearTokens();
    expect(near, isNotEmpty, reason: 'neither address answered');
    final room = await relay.create();
    room.announce({'test': true, 'app': 'conquest-test'});
    final lists = StreamController<List<NearbyRoom>>.broadcast();
    final look = relay.nearby().listen(lists.add);
    final shown = await lists.stream.firstWhere((l) => l.any((r) => r.code == room.code)).timeout(const Duration(seconds: 15));
    expect(shown.firstWhere((r) => r.code == room.code).info['test'], true);
    room.close();
    await lists.stream.firstWhere((l) => l.every((r) => r.code != room.code)).timeout(const Duration(seconds: 15));
    await look.cancel();
  });
}
