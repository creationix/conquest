// A game played with other devices: the host (a NetGame) holds the game and
// runs the computer lords; this screen shows it and moves only for the lords
// played on this device.

import '../engine/rules.dart';
import '../engine/types.dart';
import '../net/net_game.dart';
import '../net/room.dart';
import 'session.dart';
import 'store.dart';

class NetSession extends Session {
  final NetGame net;

  NetSession(this.net, {super.id}) : super(net.room!.game!, runsComputer: false) {
    net.addListener(_changed);
  }

  void _changed() {
    final g = net.room?.game;
    if (g != null && !identical(g, state)) {
      replaceState(g);
    } else {
      notifyListeners();
    }
  }

  @override
  String? dispatch(Action action) {
    // Checked here for a quick answer; the host has the last word.
    final r = tryApply(state, action);
    if (r.error != null) return r.error;
    net.request(Intent.action(action));
    return null;
  }

  @override
  bool controls(int seat) {
    final room = net.room;
    return room != null && controllerOf(room, seat) == net.me;
  }

  @override
  String? get onlineCode => net.code;

  String playedBy(int seat) => playedByIn(net, seat);

  /// Play this lord on this device.
  void take(int seat) => net.request(Intent.seat(seat, 'me'));

  /// Hand this lord to the computer.
  void release(int seat) => net.request(Intent.seat(seat, 'computer'));

  @override
  void close() {
    net.removeListener(_changed);
    super.close();
  }
}

/// Who plays a lord, in words: 'Here', 'Computer', or the device's name.
String playedByIn(NetGame net, int seat) {
  final room = net.room;
  if (room == null || seat >= room.seats.length) return '';
  final c = room.seats[seat];
  if (c.kind == 'computer') return 'Computer';
  if (c.kind == 'open') return 'Nobody yet';
  if (c.id == net.me) return 'Here';
  final d = device(room, c.id!);
  if (d == null) return 'Another device';
  // Only names from the list are shown, whatever the other device sent.
  return '${Store.deviceNames.contains(d.name) ? d.name : 'Another device'}${d.online ? '' : ' (away)'}';
}
