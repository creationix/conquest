// revision's rooms over a WebSocket: the protocol of `/_revision/room.js`
// (https://revision.studio/usage/multiplayer.md, "Rooms"). One JSON object
// per message. When the connection drops, it resumes with its token, keeping
// its id, for as long as the server keeps it (a minute).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'relay.dart';

class WsRelay implements Relay {
  final Uri url;
  WsRelay(this.url);

  /// Conquest's own rooms, shared by every address of the project.
  static final conquest = WsRelay(Uri.parse('wss://conquest.creationix.com/_revision/room'));

  @override
  Future<RelayRoom> create({String? code}) => _WsRoom.open(url, {'t': 'create', 'code': ?code});

  @override
  Future<RelayRoom> join(String code) => _WsRoom.open(url, {'t': 'join', 'code': code});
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
  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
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
  static Future<(WebSocket, Map<String, dynamic>, StreamSubscription<dynamic>)> _handshake(Uri url, Map<String, dynamic> first) async {
    final WebSocket ws;
    try {
      ws = await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 10));
    } on Object {
      throw RelayError('Can’t reach the game server', 'network');
    }
    // Pings find a connection that died quietly (a TV's Wi-Fi), and keep it open.
    ws.pingInterval = const Duration(seconds: 15);
    final reply = Completer<Map<String, dynamic>>();
    final sub = ws.listen(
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
    ws.add(jsonEncode(first));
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

  void _listen(WebSocket ws, StreamSubscription<dynamic> sub) {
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
      ws.add(m);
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

  Future<void> _dropped(WebSocket ws) async {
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
  void send(Object? data, {String? to}) {
    if (_closed) return;
    final wire = jsonEncode({'t': 'send', 'to': ?to, 'data': data});
    final ws = _ws;
    if (ws == null) {
      _pending.add(wire);
    } else {
      ws.add(wire);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    final ws = _ws;
    _ws = null;
    if (ws != null) {
      ws.add(jsonEncode({'t': 'leave'}));
      ws.close();
    }
    _sub?.cancel();
    _sub = null;
    _out.close();
  }
}

Map<String, dynamic>? _decode(Object? raw) {
  if (raw is! String) return null;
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
