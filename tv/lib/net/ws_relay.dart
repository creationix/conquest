// revision's rooms over a WebSocket: the protocol of `/_revision/room.js`
// (https://revision.studio/usage/multiplayer.md, "Rooms"). One JSON object
// per message. When the connection drops, it resumes with its token, keeping
// its id, for as long as the server keeps it (a minute).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../platform/platform.dart';
import 'relay.dart';

class WsRelay implements Relay {
  final Uri url;
  WsRelay(this.url);

  /// Conquest's own rooms, shared by every address of the project.
  static final conquest = WsRelay(roomUrl);

  @override
  Future<RelayRoom> create({String? code}) => _WsRoom.open(url, {'t': 'create', 'code': ?code});

  @override
  Future<RelayRoom> join(String code) => _WsRoom.open(url, {'t': 'join', 'code': code});

  /// Its own connection, which asks once and is told of every change; it
  /// asks again after a drop (a release of revision closes it).
  @override
  Stream<List<NearbyRoom>> nearby() {
    Socket? ws;
    var on = true;
    late final StreamController<List<NearbyRoom>> out;
    Future<void> look() async {
      var wait = const Duration(seconds: 1);
      while (on) {
        try {
          final near = await nearTokens();
          final next = await Socket.connect(url);
          if (!on) return await next.close();
          ws = next;
          next.send(jsonEncode({'t': 'nearby', 'near': near}));
          await for (final raw in next.messages) {
            final msg = _decode(raw);
            if (msg?['t'] != 'nearby' || !on) continue;
            wait = const Duration(seconds: 1);
            out.add([
              for (final r in msg!['rooms'] as List<dynamic>? ?? const [])
                if (r case {'code': final String code}) NearbyRoom(code, (r['info'] as Map<String, dynamic>?) ?? const {}),
            ]);
          }
        } on Object {
          // Not reachable now: try again.
        }
        ws = null;
        if (!on) return;
        await Future<void>.delayed(wait);
        if (wait < const Duration(seconds: 16)) wait *= 2;
      }
    }

    out = StreamController(
      onListen: look,
      onCancel: () {
        on = false;
        ws?.close();
      },
    );
    return out.stream;
  }
}

/// Tokens for the networks this device is on, IPv4 and IPv6, which can differ
/// between the devices of one home: a host announces on them and a phone looks
/// on them. One that doesn't answer (no IPv6 here) is left out.
Future<List<String>> nearTokens() async {
  Future<String?> one(String host) async {
    final body = await fetchText(Uri.parse('https://$host/_revision/address'));
    try {
      final v = body == null ? null : jsonDecode(body);
      return v is Map<String, dynamic> ? v['token'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  final got = await Future.wait([one('v4.revision.studio'), one('v6.revision.studio')]);
  return [for (final t in got) ?t];
}

/// How long a resume may take in all: the server keeps a member for 60 s.
const _resumeFor = Duration(seconds: 55);

/// Drops [room]'s connection as a network would, so it resumes: for tests.
@visibleForTesting
void dropConnection(RelayRoom room) => (room as _WsRoom)._ws?.close();

class _WsRoom implements RelayRoom {
  final Uri url;
  @override
  final String id;
  @override
  final String code;
  String _token;

  /// Every member but this one, and whether it is away.
  final _others = <String, bool>{};
  final _out = StreamController<RelayEvent>.broadcast();
  Socket? _ws;
  StreamSubscription<String>? _sub;
  var _closed = false;

  /// What was sent while the connection was down, sent once it is back.
  final _pending = <String>[];

  _WsRoom._(this.url, Map<String, dynamic> joined, this._ws)
    : id = joined['id'] as String,
      code = joined['code'] as String,
      _token = joined['token'] as String {
    _setMembers(joined, announce: false);
  }

  static Future<_WsRoom> open(Uri url, Map<String, dynamic> first) async {
    final (ws, joined, sub) = await _handshake(url, first);
    final room = _WsRoom._(url, joined, ws);
    room._listen(ws, sub);
    return room;
  }

  /// Connects, sends [first], and waits for "joined" (or an error).
  static Future<(Socket, Map<String, dynamic>, StreamSubscription<String>)> _handshake(Uri url, Map<String, dynamic> first) async {
    final Socket ws;
    try {
      ws = await Socket.connect(url);
    } on Object {
      throw RelayError('Can’t reach the game server', 'network');
    }
    final reply = Completer<Map<String, dynamic>>();
    final sub = ws.messages.listen(
      (raw) {
        if (reply.isCompleted) return;
        final msg = _decode(raw);
        if (msg?['t'] == 'joined') {
          reply.complete(msg);
        } else if (msg?['t'] == 'error') {
          reply.completeError(RelayError(_messageFor(msg!), msg['reason'] as String? ?? ''));
        }
      },
      onDone: () {
        if (!reply.isCompleted) reply.completeError(RelayError('The game server closed the connection', 'network'));
      },
      onError: (Object _) {},
    );
    ws.send(jsonEncode(first));
    try {
      final joined = await reply.future.timeout(const Duration(seconds: 10));
      sub.pause();
      return (ws, joined, sub);
    } on Object catch (e) {
      await sub.cancel();
      await ws.close();
      throw e is RelayError ? e : RelayError('The game server didn’t answer', 'network');
    }
  }

  void _listen(Socket ws, StreamSubscription<String> sub) {
    _ws = ws;
    _sub = sub;
    sub
      ..onData((raw) {
        final msg = _decode(raw);
        if (msg != null) _on(msg);
      })
      ..onDone(() => _dropped(ws))
      ..resume();
    for (final m in _pending) {
      ws.send(m);
    }
    _pending.clear();
  }

  void _on(Map<String, dynamic> msg) {
    final who = msg['id'] as String?;
    switch (msg['t']) {
      case 'message':
        _emit(RelayMessage(msg['from'] as String, msg['data']));
      case 'join' when who != null:
        _others[who] = false;
        _emit(RelayJoin(who));
      case 'away' when who != null:
        _others[who] = true;
        _emit(RelayAway(who));
      case 'back' when who != null:
        _others[who] = false;
        _emit(RelayBack(who));
      case 'leave' when who != null:
        _others.remove(who);
        _emit(RelayLeave(who));
      case 'info' || 'announced':
        break;
      case 'error':
        // A message to a member that is away or gone: the game finds out from "away" and "leave".
        break;
    }
  }

  /// The members in a "joined" reply; after a resume, what changed meanwhile.
  void _setMembers(Map<String, dynamic> joined, {required bool announce}) {
    final now = <String, bool>{
      for (final m in joined['members'] as List<dynamic>)
        if ((m as Map<String, dynamic>)['id'] != id) m['id'] as String: m['away'] == true,
    };
    if (announce) {
      for (final gone in _others.keys.where((k) => !now.containsKey(k)).toList()) {
        _emit(RelayLeave(gone));
      }
      for (final e in now.entries) {
        final was = _others[e.key];
        if (was == null) {
          _emit(RelayJoin(e.key));
          if (e.value) _emit(RelayAway(e.key));
        } else if (was != e.value) {
          _emit(e.value ? RelayAway(e.key) : RelayBack(e.key));
        }
      }
    }
    _others
      ..clear()
      ..addAll(now);
  }

  Future<void> _dropped(Socket ws) async {
    if (_closed || !identical(ws, _ws)) return;
    _ws = null;
    _sub = null;
    // 4000: the same member connected again from somewhere else, which wins.
    if (ws.closeCode == 4000) return _lost('replaced');
    final until = DateTime.now().add(_resumeFor);
    var wait = const Duration(milliseconds: 500);
    while (!_closed && DateTime.now().isBefore(until)) {
      try {
        final (next, joined, sub) = await _handshake(url, {'t': 'resume', 'token': _token});
        if (_closed) {
          await sub.cancel();
          await next.close();
          return;
        }
        _token = joined['token'] as String? ?? _token;
        _setMembers(joined, announce: true);
        _listen(next, sub);
        return;
      } on RelayError catch (e) {
        if (e.reason == 'no-member') return _lost('expired');
      }
      await Future<void>.delayed(wait);
      if (wait < const Duration(seconds: 8)) wait *= 2;
    }
    _lost('expired');
  }

  void _lost(String reason) {
    if (_closed) return;
    _closed = true;
    _emit(RelayClosed(reason));
    _out.close();
  }

  void _emit(RelayEvent e) {
    if (!_out.isClosed) _out.add(e);
  }

  @override
  List<String> get members => [id, ..._others.keys];

  @override
  Stream<RelayEvent> get events => _out.stream;

  @override
  void send(Object? data, {String? to}) => _raw(jsonEncode({'t': 'send', 'to': ?to, 'data': data}));

  /// The room's info, then the announcement on this device's networks
  /// (a resume keeps both; a room made again is announced again).
  @override
  void announce(Map<String, Object?> info) {
    _raw(jsonEncode({'t': 'info', 'info': info}));
    nearTokens().then((near) => _raw(jsonEncode({'t': 'announce', 'near': near})));
  }

  void _raw(String wire) {
    if (_closed) return;
    final ws = _ws;
    if (ws == null) {
      _pending.add(wire);
    } else {
      ws.send(wire);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    final ws = _ws;
    _ws = null;
    if (ws != null) {
      ws.send(jsonEncode({'t': 'leave'}));
      ws.close();
    }
    _sub?.cancel();
    _sub = null;
    _out.close();
  }
}

Map<String, dynamic>? _decode(String raw) {
  try {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : null;
  } on FormatException {
    return null;
  }
}

String _messageFor(Map<String, dynamic> err) => switch (err['reason']) {
  'no-room' => 'No game with that code',
  'taken' => 'That code is taken',
  'full' => 'That game is full',
  'bad-code' => 'That isn’t a game code',
  _ => err['message'] as String? ?? 'The game server said no',
};
