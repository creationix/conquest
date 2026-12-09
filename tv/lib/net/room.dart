// The shared world of a network game, as one JSON value, and the only place
// its rules live. Pure: no networking, no timers. A line-by-line port of
// src/net/room.ts (see docs/network.md), so the web game and this app agree
// on every rule and on the JSON they exchange.

import 'dart:convert';

import '../engine/rules.dart';
import '../engine/types.dart';

/// The setup of a game: rules and players (the web game's `Lobby`).
class Setup {
  Settings settings;
  List<PlayerSetup> players;
  Setup(this.settings, this.players);

  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'players': [for (final p in players) p.toJson()],
  };
  factory Setup.fromJson(Map<String, dynamic> j) =>
      Setup(Settings.fromJson(j['settings'] as Map<String, dynamic>), [for (final p in j['players'] as List) PlayerSetup.fromJson(p as Map<String, dynamic>)]);
}

class Device {
  final String id;
  String name;
  bool online;
  Device(this.id, this.name, this.online);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'online': online};
  factory Device.fromJson(Map<String, dynamic> j) => Device(j['id'] as String, j['name'] as String, j['online'] as bool);
}

/// Who plays a lord: a device (by id), the computer, or nobody yet.
class Controller {
  final String kind; // 'device' | 'computer' | 'open'
  final String? id;
  const Controller.device(String this.id) : kind = 'device';
  const Controller.computer() : kind = 'computer', id = null;
  const Controller.open() : kind = 'open', id = null;

  @override
  bool operator ==(Object other) => other is Controller && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
  @override
  String toString() => id == null ? kind : '$kind $id';

  Map<String, Object?> toJson() => {'kind': kind, 'id': ?id};
  factory Controller.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
    'device' => Controller.device(j['id'] as String),
    'computer' => const Controller.computer(),
    _ => const Controller.open(),
  };
}

class Room {
  final int v = 2;
  String code;

  /// Device currently hosting.
  String host;

  /// Number of host changes so far.
  int epoch;

  /// Increases with every change.
  int rev;

  /// Everyone who has joined, in join order (also the succession order).
  List<Device> devices;

  /// One controller per lord (lobby player index).
  List<Controller> seats;
  Setup lobby;
  GameState? game;
  Room({
    required this.code,
    required this.host,
    required this.epoch,
    required this.rev,
    required this.devices,
    required this.seats,
    required this.lobby,
    required this.game,
  });

  Map<String, Object?> toJson() => {
    'v': v,
    'code': code,
    'host': host,
    'epoch': epoch,
    'rev': rev,
    'devices': [for (final d in devices) d.toJson()],
    'seats': [for (final c in seats) c.toJson()],
    'lobby': lobby.toJson(),
    'game': game?.toJson(),
  };
  factory Room.fromJson(Map<String, dynamic> j) => Room(
    code: j['code'] as String,
    host: j['host'] as String,
    epoch: j['epoch'] as int,
    rev: j['rev'] as int,
    devices: [for (final d in j['devices'] as List) Device.fromJson(d as Map<String, dynamic>)],
    seats: [for (final c in j['seats'] as List) Controller.fromJson(c as Map<String, dynamic>)],
    lobby: Setup.fromJson(j['lobby'] as Map<String, dynamic>),
    game: j['game'] == null ? null : GameState.fromJson(j['game'] as Map<String, dynamic>),
  );
}

/// A request from a device, checked by [reduce].
class Intent {
  final String t; // setup | start | seat | action | kick | handoff | leave
  final Setup? lobby;
  final int? seat;
  final String? to; // seat: me | computer | open; handoff: a device id
  final Action? action;
  final String? device;
  const Intent(this.t, {this.lobby, this.seat, this.to, this.action, this.device});
  const Intent.seat(int this.seat, String this.to) : t = 'seat', lobby = null, action = null, device = null;
  const Intent.action(Action this.action) : t = 'action', lobby = null, seat = null, to = null, device = null;

  Map<String, Object?> toJson() => {'t': t, 'lobby': ?lobby?.toJson(), 'seat': ?seat, 'to': ?to, 'action': ?action?.toJson(), 'device': ?device};
  factory Intent.fromJson(Map<String, dynamic> j) => Intent(
    j['t'] as String,
    lobby: j['lobby'] == null ? null : Setup.fromJson(j['lobby'] as Map<String, dynamic>),
    seat: j['seat'] as int?,
    to: j['to'] as String?,
    action: j['action'] == null ? null : Action.fromJson(j['action'] as Map<String, dynamic>),
    device: j['device'] as String?,
  );
}

class RoomError implements Exception {
  final String message;
  RoomError(this.message);
  @override
  String toString() => message;
}

Never _fail(String m) => throw RoomError(m);

/// Is `b` newer than `a`?
bool newer(Room? a, Room b) => a == null || b.epoch > a.epoch || (b.epoch == a.epoch && b.rev > a.rev);

List<Controller> seatsFor(Setup lobby) => [for (final p in lobby.players) p.ai ? const Controller.computer() : const Controller.open()];

Room createRoom(String code, Device host, Setup lobby) =>
    Room(code: code, host: host.id, epoch: 0, rev: 1, devices: [Device(host.id, host.name, true)], seats: seatsFor(lobby), lobby: lobby, game: null);

Device? device(Room room, String id) {
  for (final d in room.devices) {
    if (d.id == id) return d;
  }
  return null;
}

bool isOnline(Room room, String id) => device(room, id)?.online ?? false;

/// The device that plays a lord, if it is a device.
String? controllerOf(Room room, int seat) {
  final c = seat >= 0 && seat < room.seats.length ? room.seats[seat] : null;
  return c?.kind == 'device' ? c!.id : null;
}

/// A lord nobody at the table is playing right now (open, or its device is offline).
bool unattended(Room room, int seat) {
  final c = seat >= 0 && seat < room.seats.length ? room.seats[seat] : null;
  return c == null || c.kind == 'open' || (c.kind == 'device' && !isOnline(room, c.id!));
}

Room _clone(Room r) => Room.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);

/// Make the engine's per-player computer flag match the seat.
void _syncAi(Room room, int seat) {
  final g = room.game;
  if (g == null) return;
  final p = seat < g.players.length ? g.players[seat] : null;
  final ai = room.seats[seat].kind == 'computer';
  if (p == null || !p.alive || p.ai == ai) return;
  final r = tryApply(g, Action('setAi', seat, ai: ai));
  if (r.error == null) room.game = r.state;
}

void _setSeat(Room room, int seat, Controller c) {
  room.seats[seat] = c;
  _syncAi(room, seat);
}

/// Device presence changes (joining, heartbeats): not an intent, done by the host.
Room presence(Room room, String id, String? name, bool online) {
  final r = _clone(room);
  final d = device(r, id);
  if (d != null) {
    if (d.online == online && (name == null || d.name == name)) return room;
    d.online = online;
    if (name != null && name.isNotEmpty) d.name = name;
  } else {
    if (!online) return room;
    r.devices.add(Device(id, name == null || name.isEmpty ? 'Device' : name, true));
  }
  r.rev++;
  return r;
}

/// Validate and apply an intent from a device. Throws [RoomError] on refusal.
Room reduce(Room room, String from, Intent intent) {
  final r = _clone(room);
  final isHost = from == r.host;
  final game = r.game;
  switch (intent.t) {
    case 'setup':
      if (!isHost) _fail('Only the host can change the setup');
      if (game != null) _fail('The game has started');
      final l = intent.lobby;
      if (l == null || l.players.length < 2 || l.players.length > maxPlayers) _fail('Choose 2 to $maxPlayers players');
      // Keep claims on seats that are still people.
      r.seats = [
        for (var i = 0; i < l.players.length; i++)
          l.players[i].ai ? const Controller.computer() : (i < r.seats.length && r.seats[i].kind == 'device' ? r.seats[i] : const Controller.open()),
      ];
      r.lobby = l;
    case 'start':
      if (!isHost) _fail('Only the host can start');
      if (game != null) _fail('Already started');
      // Lords nobody claimed are played on the host's device (pass and play).
      r.seats = [for (final c in r.seats) c.kind == 'open' ? Controller.device(r.host) : c];
      r.game = createGame(r.lobby.settings, r.lobby.players);
    case 'seat':
      final seat = intent.seat ?? -1;
      if (seat < 0 || seat >= r.seats.length) _fail('No such lord');
      if (game != null && !(seat < game.players.length && game.players[seat].alive)) _fail('That lord is out of the game');
      final current = r.seats[seat];
      final mine = current.kind == 'device' && current.id == from;
      if (intent.to == 'me') {
        if (game == null && r.lobby.players[seat].ai) _fail('That lord is a computer player');
        // Take a lord that is free, computer-played, or whose device is gone; the host may take any.
        if (!mine && !isHost && current.kind == 'device' && isOnline(r, current.id!)) _fail('Someone else is playing that lord');
        _setSeat(r, seat, Controller.device(from));
      } else {
        if (!mine && !isHost) _fail('Only that lord’s player or the host can do that');
        if (game == null && intent.to == 'computer' && !r.lobby.players[seat].ai) {
          // Before the start, giving up a seat just frees it.
          _setSeat(r, seat, const Controller.open());
        } else {
          _setSeat(r, seat, intent.to == 'computer' ? const Controller.computer() : const Controller.open());
        }
      }
    case 'action':
      if (game == null) _fail('The game has not started');
      final action = intent.action;
      final seat = action?.player ?? -1;
      final c = seat >= 0 && seat < r.seats.length ? r.seats[seat] : null;
      if (c == null || c.kind != 'device' || c.id != from) _fail('You are not playing that lord');
      final res = tryApply(game, action!);
      if (res.error != null) _fail(res.error!);
      r.game = res.state;
      // A lord handed to the computer from inside the game.
      if (action.type == 'setAi') r.seats[seat] = action.ai == true ? const Controller.computer() : Controller.device(from);
    case 'kick':
      if (!isHost) _fail('Only the host can remove devices');
      if (intent.device == r.host) _fail('The host cannot remove itself');
      r.devices = [
        for (final d in r.devices)
          if (d.id != intent.device) d,
      ];
      for (var i = 0; i < r.seats.length; i++) {
        final c = r.seats[i];
        if (c.kind == 'device' && c.id == intent.device) _setSeat(r, i, game != null ? const Controller.computer() : const Controller.open());
      }
    case 'leave':
      for (var i = 0; i < r.seats.length; i++) {
        final c = r.seats[i];
        if (c.kind == 'device' && c.id == from) _setSeat(r, i, game != null ? const Controller.computer() : const Controller.open());
      }
      device(r, from)?.online = false;
    case 'handoff':
      if (!isHost) _fail('Only the host can hand over hosting');
      final to = intent.to ?? '';
      if (!isOnline(r, to) || to == r.host) _fail('That device is not here');
      r.host = to;
      r.epoch++;
    default:
      _fail('Unknown request');
  }
  r.rev++;
  return r;
}

/// A device that took over hosting (failover): mark the old host offline.
Room takeOver(Room room, String newHost) {
  final r = _clone(room);
  final old = device(r, r.host);
  if (old != null && old.id != newHost) old.online = false;
  device(r, newHost)?.online = true;
  r.host = newHost;
  r.epoch++;
  r.rev++;
  return r;
}

/// Devices that would take over if the host vanished, best first.
List<String> succession(Room room) => [
  for (final d in room.devices)
    if (d.id != room.host && d.online) d.id,
];

/// Automatic moves the host should make now: computer lords, and lords whose
/// device is offline or that nobody plays once they have waited long enough.
List<int> automaticSeats(Room room, Map<int, int> waitingSince, int now, int grace) {
  final g = room.game;
  if (g == null || g.phase == 'over') return [];
  final out = <int>[];
  for (final seat in pendingSeats(g)) {
    if (seat < 0 || seat >= room.seats.length) continue;
    final c = room.seats[seat];
    if (c.kind == 'computer') {
      out.add(seat);
    } else if (unattended(room, seat) && now - (waitingSince[seat] ?? now) >= grace) {
      out.add(seat);
    }
  }
  return out;
}

/// Lords the game is waiting on.
List<int> pendingSeats(GameState g) => actors(g);
