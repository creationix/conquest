// Rooms by code, with the server relaying messages between their members:
// revision's rooms (https://revision.studio/usage/multiplayer.md, "Rooms").
// [WsRelay] (ws_relay.dart) talks to revision; [LocalRelay] is an in-memory
// one, for tests and for trying the game's network play without a server.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

/// Something that happened in a relay room.
sealed class RelayEvent {}

/// A member sent this (to everyone, or to us alone).
class RelayMessage extends RelayEvent {
  final String from;
  final Object? data;
  RelayMessage(this.from, this.data);
}

class RelayJoin extends RelayEvent {
  final String id;
  RelayJoin(this.id);
}

/// A member's connection dropped: it has a minute to come back.
class RelayAway extends RelayEvent {
  final String id;
  RelayAway(this.id);
}

/// A member that was away is back, as itself.
class RelayBack extends RelayEvent {
  final String id;
  RelayBack(this.id);
}

/// A member is gone for good (it left, or was away too long).
class RelayLeave extends RelayEvent {
  final String id;
  RelayLeave(this.id);
}

/// This device lost the room for good: it could not get back in time, or
/// the same member connected from somewhere else.
class RelayClosed extends RelayEvent {
  final String reason;
  RelayClosed(this.reason);
}

class RelayError implements Exception {
  /// revision's reason: taken, no-room, no-member, away, full, too-large,
  /// bad-code, protocol; or network, when the server could not be reached.
  final String reason;
  final String message;
  RelayError(this.message, [this.reason = '']);
  @override
  String toString() => message;
}

/// A room shown to devices on the same network as its host.
class NearbyRoom {
  final String code;
  final Map<String, dynamic> info;
  NearbyRoom(this.code, this.info);
}

abstract class Relay {
  /// A new room, with [code] if it is free (to reopen a saved game), or a fresh one.
  Future<RelayRoom> create({String? code});

  /// The room with this code; throws [RelayError] when there is none.
  Future<RelayRoom> join(String code);

  /// The rooms announced on this device's networks: at once, and again on
  /// each change, until the subscription is cancelled.
  Stream<List<NearbyRoom>> nearby();
}

abstract class RelayRoom {
  /// This member's id in the room.
  String get id;
  String get code;

  /// Everyone in the room now, this member included.
  List<String> get members;
  Stream<RelayEvent> get events;

  /// To one member, or (with no [to]) to everyone else.
  void send(Object? data, {String? to});

  /// Show this room to devices on the same network, described by [info];
  /// again, to change what it says.
  void announce(Map<String, Object?> info);
  void close();
}

/// What codes are made of, as revision makes them: no vowels (no accidental
/// words) and nothing that looks alike.
const codeLetters = 'BCDFGHJKLMNPQRSTVWXZ23456789';

String newCode([Random? rng]) {
  final r = rng ?? Random();
  return String.fromCharCodes([for (var i = 0; i < 4; i++) codeLetters.codeUnitAt(r.nextInt(codeLetters.length))]);
}

/// What someone typed, as a code: upper case, without spaces or dashes, at
/// most eight characters.
String normalizeCode(String text) {
  final s = text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  return s.length > 8 ? s.substring(0, 8) : s;
}

/// Every room in memory. Messages go through JSON, as on the wire, and arrive
/// on a later microtask.
class LocalRelay implements Relay {
  final _rooms = <String, _LocalRoom>{};
  var _next = 0;
  final _watchers = <StreamController<List<NearbyRoom>>>{};

  @override
  Stream<List<NearbyRoom>> nearby() {
    late final StreamController<List<NearbyRoom>> c;
    c = StreamController(
      onListen: () {
        _watchers.add(c);
        c.add(_announced());
      },
      onCancel: () => _watchers.remove(c),
    );
    return c.stream;
  }

  List<NearbyRoom> _announced() => [
    for (final r in _rooms.values)
      if (r.info case final info?) NearbyRoom(r.code, info),
  ];

  void _nearbyChanged() {
    final rooms = _announced();
    for (final c in _watchers) {
      scheduleMicrotask(() => c.add(rooms));
    }
  }

  @override
  Future<RelayRoom> create({String? code}) async {
    if (code != null && _rooms.containsKey(code)) throw RelayError('That code is taken', 'taken');
    var c = code ?? newCode();
    while (_rooms.containsKey(c)) {
      c = newCode();
    }
    final room = _rooms[c] = _LocalRoom(this, c);
    return room._add('m${++_next}');
  }

  @override
  Future<RelayRoom> join(String code) async {
    final room = _rooms[code];
    if (room == null) throw RelayError('No game with that code', 'no-room');
    return room._add('m${++_next}');
  }

  /// A member's connection drops for good (a phone that went away).
  void drop(String code, String id) => _rooms[code]?._remove(id);

  /// The server restarts: every room is gone, and every member finds out
  /// when its resume fails.
  void restart() {
    final rooms = _rooms.values.toList();
    _rooms.clear();
    _nearbyChanged();
    for (final room in rooms) {
      for (final m in room.members.values) {
        m._emit(RelayClosed('expired'));
        scheduleMicrotask(m._out.close);
      }
    }
  }

  /// A member's connection drops for now, or comes back.
  void away(String code, String id) => _rooms[code]?._tell(id, RelayAway(id));
  void back(String code, String id) => _rooms[code]?._tell(id, RelayBack(id));
}

class _LocalRoom {
  final LocalRelay relay;
  final String code;
  final members = <String, _LocalMember>{};
  Map<String, dynamic>? info;
  _LocalRoom(this.relay, this.code);

  _LocalMember _add(String id) {
    final m = _LocalMember(this, id);
    for (final other in members.values) {
      other._emit(RelayJoin(id));
    }
    members[id] = m;
    return m;
  }

  void _tell(String about, RelayEvent e) {
    for (final m in members.values) {
      if (m.id != about) m._emit(e);
    }
  }

  void _remove(String id) {
    final m = members.remove(id);
    if (m == null) return;
    m._out.close();
    for (final other in members.values) {
      other._emit(RelayLeave(id));
    }
    if (members.isEmpty && identical(relay._rooms[code], this)) {
      relay._rooms.remove(code);
      if (info != null) relay._nearbyChanged();
    }
  }
}

class _LocalMember implements RelayRoom {
  final _LocalRoom room;
  @override
  final String id;
  final _out = StreamController<RelayEvent>.broadcast();
  _LocalMember(this.room, this.id);

  @override
  String get code => room.code;
  @override
  List<String> get members => room.members.keys.toList();
  @override
  Stream<RelayEvent> get events => _out.stream;

  void _emit(RelayEvent e) => scheduleMicrotask(() {
    if (!_out.isClosed) _out.add(e);
  });

  @override
  void send(Object? data, {String? to}) {
    if (!room.members.containsKey(id)) return;
    final wire = jsonEncode(data);
    for (final m in room.members.values) {
      if (m.id == id || (to != null && m.id != to)) continue;
      m._emit(RelayMessage(id, jsonDecode(wire)));
    }
  }

  @override
  void announce(Map<String, Object?> info) {
    room.info = jsonDecode(jsonEncode(info)) as Map<String, dynamic>;
    room.relay._nearbyChanged();
  }

  @override
  void close() => room._remove(id);
}
