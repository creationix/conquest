// Network runtime: one NetGame per device, hosting or not. A port of
// src/net/net.ts (see docs/network.md) onto rooms by code with a relay:
// every device stays in the relay room, and which one hosts is part of the
// shared [Room], so a handoff or a failover never needs the code again. The
// relay's join and leave events say who is here, in place of heartbeats.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../engine/ai.dart';
import '../engine/rules.dart';
import '../engine/types.dart';
import 'relay.dart';
import 'room.dart';

enum NetStatus { connecting, online, reconnecting, closed, removed }

/// How long the game waits for a lord whose device is away before the
/// computer plays for them; how much longer each device waits, in turn, to
/// take over from a host that left.
class NetTimes {
  final int autopilotGrace, failoverStep;

  /// How long everyone waits for a host whose connection dropped to come
  /// back, before the next device in line takes over.
  final int hostAwayGrace;
  const NetTimes({this.autopilotGrace = 25000, this.failoverStep = 5000, this.hostAwayGrace = 10000});
}

class NetGame extends ChangeNotifier {
  final Relay relay;

  /// This device's id (kept for good), and the name others see.
  final String me;
  String name;
  String code;
  Room? room;
  bool get isHost => room?.host == me;
  NetStatus status = NetStatus.connecting;

  /// Something we asked for was refused, or the connection had trouble.
  void Function(String message)? onError;

  /// Every new room, to keep: any device can bring the game back from it.
  void Function(Room room)? onSave;

  final NetTimes times;
  final int Function() _now;

  RelayRoom? _conn;

  /// This device's id in the relay room.
  @visibleForTesting
  String? get memberId => _conn?.id;
  StreamSubscription<RelayEvent>? _sub;
  bool _ended = false;

  /// Host: which device each relay member is.
  final _deviceOf = <String, String>{};

  /// Not host: the relay member that hosts.
  String? _hostMember;
  Timer? _takeover;

  /// The host's member id while it is away (and someone may take over).
  String? _awayHost;

  /// Host: members whose connection dropped, who may come back.
  final _away = <String>{};

  // Autopilot (host).
  final _waitingSince = <int, int>{};
  final _autopilot = <int>{};
  Timer? _autoTimer;

  /// Whether this device shows the game nearby while it hosts.
  final bool nearby;

  /// The connection the game was last announced on.
  RelayRoom? _announcedOn;

  NetGame._(this.relay, this.me, this.name, this.code, this.times, int Function()? now, this.nearby)
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Host a new game.
  static Future<NetGame> host(
    Relay relay,
    String me,
    String name,
    Setup setup, {
    NetTimes times = const NetTimes(),
    int Function()? now,
    bool nearby = true,
  }) async {
    final conn = await relay.create();
    final g = NetGame._(relay, me, name, conn.code, times, now, nearby);
    g._attach(conn);
    g._commit(createRoom(conn.code, Device(me, name, true), setup));
    return g;
  }

  /// Host a game already under way (one saved on this device): the lords
  /// people play here stay here, the computer keeps its own, and others can
  /// join and take any lord that isn't played on another online device.
  /// Under [code], if it is free: the one the game had before, so devices
  /// that played it find it again.
  static Future<NetGame> hostGame(
    Relay relay,
    String me,
    String name,
    GameState game, {
    String? code,
    NetTimes times = const NetTimes(),
    int Function()? now,
    bool nearby = true,
  }) async {
    RelayRoom conn;
    try {
      conn = await relay.create(code: code);
    } on RelayError catch (e) {
      if (code == null || e.reason != 'taken') rethrow;
      conn = await relay.create();
    }
    final g = NetGame._(relay, me, name, conn.code, times, now, nearby);
    g._attach(conn);
    final setup = Setup(game.settings.copy(), [
      for (final p in game.players) PlayerSetup(p.name, p.color, p.ai, aiDepth: p.aiDepth, personality: p.personality),
    ]);
    g._commit(
      createRoom(conn.code, Device(me, name, true), setup)
        ..seats = [for (final p in game.players) p.ai ? const Controller.computer() : Controller.device(me)]
        ..game = game,
    );
    return g;
  }

  /// Join someone's game by its code. Throws [RelayError] when there is none.
  static Future<NetGame> join(
    Relay relay,
    String me,
    String name,
    String code, {
    NetTimes times = const NetTimes(),
    int Function()? now,
    bool nearby = true,
  }) async {
    final conn = await relay.join(code);
    final g = NetGame._(relay, me, name, code, times, now, nearby);
    g._attach(conn);
    g._hello();
    return g;
  }

  /// Bring back a saved game: rejoin it if anyone has it open, or reopen it
  /// under its code and host it.
  static Future<NetGame> resume(
    Relay relay,
    String me,
    String name,
    Room saved, {
    NetTimes times = const NetTimes(),
    int Function()? now,
    bool nearby = true,
  }) async {
    try {
      final g = await join(relay, me, name, saved.code, times: times, now: now, nearby: nearby);
      g.room = saved;
      g.status = NetStatus.reconnecting;
      return g;
    } on RelayError {
      final conn = await relay.create(code: saved.code);
      final g = NetGame._(relay, me, name, saved.code, times, now, nearby);
      g._attach(conn);
      g._commit(takeOver(saved, me));
      return g;
    }
  }

  /// Back into a game this device was in when the app closed: join it if
  /// it is still open. A device that was hosting opens it again under its
  /// code; any other waits for the host (throws `no-room` until then).
  static Future<NetGame> rejoin(
    Relay relay,
    String me,
    String name,
    Room saved, {
    NetTimes times = const NetTimes(),
    int Function()? now,
    bool nearby = true,
  }) async {
    try {
      final g = await join(relay, me, name, saved.code, times: times, now: now, nearby: nearby);
      g.room = saved;
      g.status = NetStatus.reconnecting;
      return g;
    } on RelayError catch (e) {
      if (e.reason != 'no-room' || saved.host != me) rethrow;
      final RelayRoom conn;
      try {
        conn = await relay.create(code: saved.code);
      } on RelayError catch (e) {
        // Opened by someone else meanwhile: join that.
        if (e.reason == 'taken') return rejoin(relay, me, name, saved, times: times, now: now, nearby: nearby);
        rethrow;
      }
      final g = NetGame._(relay, me, name, saved.code, times, now, nearby);
      g._attach(conn);
      // The others are away until they come back and say hello.
      var r = presence(saved, me, name, true);
      for (final d in saved.devices) {
        if (d.id != me) r = presence(r, d.id, null, false);
      }
      g._commit(takeOver(r, me), force: true);
      return g;
    }
  }

  /// The name others see for this device.
  void rename(String next) {
    if (next.isEmpty || next == name) return;
    name = next;
    if (_ended) return;
    if (isHost) {
      _commit(presence(room!, me, next, true));
      _announcedOn = null;
      _announce();
    } else {
      _hello();
    }
  }

  /// What the nearby list says about a game this device hosts.
  void _announce() {
    final conn = _conn, game = room?.game;
    if (!nearby || conn == null || game == null || !isHost || identical(_announcedOn, conn)) return;
    _announcedOn = conn;
    conn.announce({
      'app': 'conquest',
      'host': name,
      'lords': [for (final p in game.players) p.name],
      'colors': [for (final p in game.players) p.color],
    });
  }

  // ---------------------------------------------------------------------------

  void _attach(RelayRoom conn) {
    _sub?.cancel();
    _conn = conn;
    _sub = conn.events.listen(_on);
  }

  void _send(Map<String, Object?> msg, {String? to}) => _conn?.send(msg, to: to);

  void _hello({String? to}) => _send({'t': 'hello', 'device': me, 'name': name}, to: to);

  void _error(String m) => onError?.call(m);

  void _setStatus(NetStatus s) {
    if (status == s) return;
    status = s;
    notifyListeners();
  }

  /// Ask for a change. The result arrives as a new room, or as an error.
  void request(Intent intent) {
    if (_ended) return;
    if (isHost) {
      scheduleMicrotask(() => _apply(me, intent, _error));
    } else if (_hostMember != null) {
      _send({'t': 'intent', 'intent': intent.toJson()}, to: _hostMember);
    } else {
      _error('Not connected yet');
    }
  }

  /// Leave the game: your lords go to the computer. A host hands the game to
  /// another device first, if there is one.
  void leave() {
    if (_ended) return;
    final r = room;
    if (isHost && r != null) {
      final next = r.game != null ? succession(r).firstOrNull : null;
      if (next != null) {
        _apply(me, const Intent('leave'), (_) {});
        _apply(me, Intent('handoff', to: next), (_) {});
      }
    } else {
      request(const Intent('leave'));
    }
    end();
  }

  /// Host: end the game for everyone.
  void closeForEveryone() {
    _send({'t': 'bye', 'reason': 'closed'});
    end();
  }

  /// Stop all networking.
  void end() {
    if (_ended) return;
    _ended = true;
    _autoTimer?.cancel();
    _takeover?.cancel();
    _sub?.cancel();
    // A moment for the last messages to go out.
    final conn = _conn;
    _conn = null;
    Timer(const Duration(milliseconds: 300), () => conn?.close());
  }

  @override
  void dispose() {
    end();
    super.dispose();
  }

  // ---------------------------------------------------------------------------

  void _on(RelayEvent e) {
    if (_ended) return;
    switch (e) {
      case RelayMessage(:final from, :final data):
        if (data is! Map<String, dynamic>) return;
        try {
          _message(from, data);
        } on FormatException {
          // Ignore what cannot be read.
        } on TypeError {
          // Ignore what cannot be read.
        }
      case RelayJoin():
        // Newcomers introduce themselves with "hello".
        break;
      case RelayAway(:final id):
        if (isHost) {
          _away.add(id);
          _offlineUnlessElsewhere(_deviceOf[id]);
        } else if (id == _hostMember) {
          _awayHost = id;
          _hostLost(grace: times.hostAwayGrace);
        }
      case RelayBack(:final id):
        if (isHost) {
          _away.remove(id);
          final d = _deviceOf[id];
          // Someone we don't know (a host we took over from): it learns the game, then says hello.
          if (d == null) {
            _commit(room!, to: id, force: true);
          } else {
            _commit(presence(room!, d, null, true));
          }
        } else if (id == _awayHost && _hostMember == null) {
          _takeover?.cancel();
          _hostMember = id;
          _awayHost = null;
          _setStatus(NetStatus.online);
        }
      case RelayLeave(:final id):
        if (isHost) {
          _away.remove(id);
          _offlineUnlessElsewhere(_deviceOf.remove(id));
        } else if (id == _hostMember || (id == _awayHost && _hostMember == null)) {
          _awayHost = null;
          _hostLost();
        }
      case RelayClosed(:final reason):
        if (reason == 'replaced') {
          // This device connected again from somewhere else, which plays on.
          _error('This game was opened again elsewhere');
          _setStatus(NetStatus.closed);
          end();
        } else {
          _rebuild();
        }
    }
  }

  /// The room is gone from the server (it restarted, or this device was
  /// away too long): put it back under the same code. The host reopens it,
  /// the others join it; if the host doesn't, the next in line reopens it
  /// and takes over, after the same wait as for a host that dropped.
  Future<void> _rebuild() async {
    final conn = _conn;
    _conn = null;
    _sub?.cancel();
    _sub = null;
    conn?.close();
    _hostMember = null;
    _awayHost = null;
    _takeover?.cancel();
    _deviceOf.clear();
    _away.clear();
    _setStatus(NetStatus.reconnecting);
    final r = room;
    final order = r == null ? <String>[] : succession(r);
    final hosting = r == null || r.host == me;
    final rank = order.indexOf(me).clamp(0, order.length);
    final reopenAt = _now() + (hosting ? 0 : times.hostAwayGrace + rank * times.failoverStep);
    final giveUpAt = _now() + 120000;
    var wait = 500;
    while (!_ended && _now() < giveUpAt) {
      try {
        if (r != null && _now() >= reopenAt) {
          try {
            final c = await relay.create(code: code);
            if (_ended) return c.close();
            _attach(c);
            _commit(r.host == me ? r : takeOver(r, me), force: true);
            return;
          } on RelayError catch (e) {
            if (e.reason != 'taken') rethrow;
          }
        }
        final c = await relay.join(code);
        if (_ended) return c.close();
        _attach(c);
        _hello();
        return;
      } on RelayError catch (e) {
        if (e.reason != 'no-room' && e.reason != 'network') {
          _error(e.message);
          break;
        }
      }
      await Future<void>.delayed(Duration(milliseconds: wait));
      wait = (wait * 2).clamp(0, 4000);
    }
    if (_ended) return;
    _error('Lost the connection to the game');
    _setStatus(NetStatus.closed);
    end();
  }

  /// Host: a device is offline once none of its connections is here.
  void _offlineUnlessElsewhere(String? d) {
    if (d == null) return;
    final here = _deviceOf.entries.any((e) => e.value == d && !_away.contains(e.key));
    if (!here) _commit(presence(room!, d, null, false));
  }

  void _message(String from, Map<String, dynamic> msg) {
    switch (msg['t']) {
      case 'hello':
        if (!isHost) return;
        final device = _clip(msg['device'] as String, 64);
        _deviceOf[from] = device;
        _commit(presence(room!, device, _clip(msg['name'] as String? ?? 'Device', 32), true), to: from, force: true);
      case 'intent':
        final device = _deviceOf[from];
        if (!isHost || device == null) return;
        _apply(device, Intent.fromJson(msg['intent'] as Map<String, dynamic>), (m) => _send({'t': 'error', 'message': m}, to: from));
      case 'room':
        final next = Room.fromJson(msg['room'] as Map<String, dynamic>);
        if (room != null && !newer(room, next) && status == NetStatus.online) return;
        _takeover?.cancel();
        _awayHost = null;
        // A handoff names who is who, so everyone turns to the new host at once.
        final members = msg['members'] as Map<String, dynamic>?;
        final hostMember = members == null ? from : members.entries.where((e) => e.value == next.host).map((e) => e.key).firstOrNull;
        if (next.host == me) {
          // Hosting was handed to us.
          _deviceOf
            ..clear()
            ..addAll({
              for (final e in members?.entries ?? const <MapEntry<String, dynamic>>[])
                if (e.key != _conn?.id) e.key: e.value as String,
            });
          _hostMember = null;
          _commit(next, force: true);
          return;
        }
        final introduce = hostMember != null && hostMember != _hostMember;
        _hostMember = hostMember;
        room = next;
        code = next.code;
        onSave?.call(next);
        // A device that took over hosting learns who we are.
        if (introduce) _hello(to: hostMember);
        _setStatus(NetStatus.online);
        notifyListeners();
      case 'error':
        _error(msg['message'] as String);
      case 'bye':
        _ended = true;
        _sub?.cancel();
        _conn?.close();
        _setStatus(msg['reason'] == 'removed' ? NetStatus.removed : NetStatus.closed);
    }
  }

  static String _clip(String s, int n) => s.length > n ? s.substring(0, n) : s;

  // ---------------------------------------------------------------------------
  // Hosting

  void _apply(String from, Intent intent, void Function(String) reply) {
    final r = room;
    if (!isHost || r == null) return;
    Room next;
    try {
      next = reduce(r, from, intent);
    } on RoomError catch (e) {
      return reply(e.message);
    }
    if (intent.t == 'kick') {
      for (final e in _deviceOf.entries.toList()) {
        if (e.value == intent.device) {
          _send({'t': 'bye', 'reason': 'removed'}, to: e.key);
          _deviceOf.remove(e.key);
        }
      }
    }
    if (intent.t == 'handoff') {
      // Everyone hears of the new host; it also learns who is who.
      room = next;
      _hostMember = _deviceOf.entries.where((e) => e.value == intent.to).map((e) => e.key).firstOrNull;
      _send({
        't': 'room',
        'room': next.toJson(),
        'members': {..._deviceOf, ?_conn?.id: me},
      });
      _autoTimer?.cancel();
      onSave?.call(next);
      notifyListeners();
      return;
    }
    _commit(next);
  }

  /// Publish a new room: to everyone, or (when only it is new to them) to one member.
  void _commit(Room next, {String? to, bool force = false}) {
    final changed = !identical(next, room);
    room = next;
    if (changed || force) _send({'t': 'room', 'room': next.toJson()}, to: changed ? null : to);
    onSave?.call(next);
    _announce();
    _setStatus(NetStatus.online);
    notifyListeners();
    _scheduleAutomatic();
  }

  /// Computer lords move after a short pause; absent lords after the grace period.
  void _scheduleAutomatic() {
    _autoTimer?.cancel();
    _autoTimer = null;
    final r = room, g = r?.game;
    if (r == null || g == null || g.phase == 'over' || !isHost || _ended) return;
    final now = _now();
    _autopilot.removeWhere((seat) => !unattended(r, seat));
    final pending = pendingSeats(g).toSet();
    _waitingSince.removeWhere((seat, _) => !pending.contains(seat));
    for (final seat in pending) {
      _waitingSince.putIfAbsent(seat, () => _autopilot.contains(seat) ? now - times.autopilotGrace + paceFor(g) : now);
    }
    final computerNow = pending.any((seat) => seat < r.seats.length && r.seats[seat].kind == 'computer');
    int? wait = computerNow ? paceFor(g) : null;
    for (final seat in pending) {
      if (seat >= r.seats.length || r.seats[seat].kind == 'computer' || !unattended(r, seat)) continue;
      final w = (_waitingSince[seat]! + times.autopilotGrace - now).clamp(300, 1 << 30);
      wait = wait == null ? w : (w < wait ? w : wait);
    }
    if (wait == null) return;
    _autoTimer = Timer(Duration(milliseconds: wait), _runAutomatic);
  }

  void _runAutomatic() {
    _autoTimer = null;
    final r = room, g = r?.game;
    if (r == null || g == null || !isHost || _ended) return;
    for (final seat in automaticSeats(r, _waitingSince, _now(), times.autopilotGrace)) {
      if (unattended(r, seat)) _autopilot.add(seat);
      final action = chooseAction(g, seat);
      if (action == null) continue;
      var res = tryApply(g, action);
      if (res.error != null) {
        final fallback = g.phase == 'trade'
            ? Action('ready', seat, ready: true)
            : (g.phase == 'conquest' && g.conquest.plan != null ? Action('cancel', seat) : Action('done', seat));
        res = tryApply(g, fallback);
        if (res.error != null) continue;
      }
      final next = Room.fromJson(r.toJson())
        ..game = res.state
        ..rev = r.rev + 1;
      _commit(next);
      return;
    }
    _scheduleAutomatic();
  }

  // ---------------------------------------------------------------------------
  // The host left

  /// Devices take over in their turn: the first at once, each next one a step
  /// later if nobody has by then.
  void _hostLost({int grace = 0}) {
    _hostMember = null;
    final r = room;
    if (r == null) {
      _error('The game is gone');
      _setStatus(NetStatus.closed);
      return;
    }
    _setStatus(NetStatus.reconnecting);
    final order = succession(r);
    final rank = order.indexOf(me).clamp(0, order.length);
    _takeover?.cancel();
    _takeover = Timer(Duration(milliseconds: grace + rank * times.failoverStep), () {
      if (_ended || _hostMember != null) return;
      _awayHost = null;
      _deviceOf.clear();
      _away.clear();
      _commit(takeOver(room!, me));
    });
  }
}
