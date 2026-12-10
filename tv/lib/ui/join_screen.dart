// Joining a game another device hosts: choose it from the games nearby, or
// type its code (a keypad of buttons, for a remote or a finger); then choose
// the lords to play on this device.

import 'dart:async';

import 'package:flutter/widgets.dart' hide Intent;

import '../net/net_game.dart';
import '../net/relay.dart';
import '../net/room.dart';
import '../net/ws_relay.dart';
import 'net_session.dart';
import 'saves_screen.dart' show NameField;
import 'store.dart';
import 'widgets.dart';

class JoinScreen extends StatefulWidget {
  final void Function(NetGame net) onPlay;
  final VoidCallback onBack;

  /// Where games are: revision's rooms, or one in memory for tests.
  final Relay? relay;
  const JoinScreen({super.key, required this.onPlay, required this.onBack, this.relay});
  @override
  State<JoinScreen> createState() => JoinScreenState();
}

class JoinScreenState extends State<JoinScreen> {
  String _code = Store.lastCode;
  NetGame? _net;
  bool _joining = false;
  String? _error;
  late final Relay _relay = widget.relay ?? WsRelay.conquest;

  /// Conquest games announced on this network.
  var _nearby = <NearbyRoom>[];
  StreamSubscription<List<NearbyRoom>>? _look;
  final _name = TextEditingController(text: Store.deviceName);
  final _firstNearby = FocusNode(debugLabel: 'first game nearby');

  @override
  void initState() {
    super.initState();
    _look = _relay.nearby().listen((rooms) {
      if (!mounted) return;
      final appeared = _nearby.isEmpty;
      final games = [
        for (final r in rooms)
          if (r.info['app'] == 'conquest') r,
      ];
      setState(() => _nearby = games);
      // The first game found takes the remote's focus, unless a code is being typed.
      if (appeared && games.isNotEmpty && _code.isEmpty && _net == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _firstNearby.requestFocus());
      }
    });
  }

  @override
  void dispose() {
    _look?.cancel();
    _name.dispose();
    _firstNearby.dispose();
    _net?.removeListener(_changed);
    super.dispose();
  }

  void _saveName() {
    final n = _name.text.trim();
    if (n.isNotEmpty) Store.deviceName = n.length > 32 ? n.substring(0, 32) : n;
  }

  void _changed() => setState(() {});

  /// Back: from the lords to the code, from the code to the title.
  void back() {
    final net = _net;
    if (net == null) return widget.onBack();
    net.removeListener(_changed);
    net.end();
    setState(() => _net = null);
  }

  Future<void> _join([String? code]) async {
    code ??= _code;
    _saveName();
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final net = await NetGame.join(_relay, Store.deviceId, Store.deviceName, code);
      if (!mounted) return net.end();
      Store.lastCode = code;
      net.onError = (m) {
        if (mounted) setState(() => _error = m);
      };
      net.addListener(_changed);
      setState(() => _net = net);
    } on RelayError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _type(String c) => setState(() {
    _error = null;
    _code = normalizeCode(_code + c);
  });

  @override
  Widget build(BuildContext context) {
    final net = _net;
    return Center(
      child: SizedBox(
        width: fitWidth(context, 520),
        child: SingleChildScrollView(child: net == null ? _keypad() : _lords(net)),
      ),
    );
  }

  Widget _keypad() {
    const perRow = 7;
    final keys = codeLetters.split('');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Join a game', style: tTitle),
        const SizedBox(height: 12),
        Text('GAMES NEARBY', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 6),
        if (_nearby.isEmpty)
          const Text('None yet. A game shows up here once its host chooses Play online in the menu.', style: tMuted)
        else
          for (final (i, r) in _nearby.indexed) ...[
            TvButton(
              'Game ${r.code}',
              sub: _describe(r.info),
              dots: [
                for (final c in r.info['colors'] as List<dynamic>? ?? const [])
                  if (c is int) lordFill(c),
              ],
              primary: i == 0,
              autofocus: i == 0,
              focusNode: i == 0 ? _firstNearby : null,
              onPressed: _joining ? null : () => _join(r.code),
            ),
            const SizedBox(height: 6),
          ],
        const SizedBox(height: 14),
        Text('OR TYPE ITS CODE', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 2),
        const Text('It’s in the menu of the device hosting the game.', style: tMuted),
        const SizedBox(height: 8),
        Center(
          child: Text(
            _code.isEmpty ? '····' : _code,
            style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: 10, color: _code.isEmpty ? muted : accent),
          ),
        ),
        const SizedBox(height: 12),
        for (var r = 0; r < keys.length; r += perRow)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                for (final k in keys.sublist(r, r + perRow))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: TvButton(k, autofocus: _nearby.isEmpty && r == 0 && k == keys.first && _code.isEmpty, onPressed: () => _type(k)),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: TvButton('Delete', onPressed: _code.isEmpty ? null : () => setState(() => _code = _code.substring(0, _code.length - 1)))),
            const SizedBox(width: 10),
            Expanded(
              child: TvButton(
                _joining ? 'Joining…' : 'Join',
                primary: true,
                autofocus: _nearby.isEmpty && _code.length >= 4,
                onPressed: _code.length >= 4 && !_joining ? _join : null,
              ),
            ),
          ],
        ),
        if (_error case final e?) ...[const SizedBox(height: 10), Text(e, style: tBody.copyWith(color: danger))],
        const SizedBox(height: 14),
        Text('THIS DEVICE’S NAME', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 6),
        NameField(controller: _name, autofocus: false, onSubmitted: (_) => _saveName()),
        const SizedBox(height: 4),
        const Text('The other players see it next to the lords you play.', style: tSmall),
        const SizedBox(height: 10),
        TvButton('Back', onPressed: widget.onBack),
      ],
    );
  }

  static String _describe(Map<String, dynamic> info) {
    final lords = [for (final l in info['lords'] as List<dynamic>? ?? const []) '$l'];
    return [if (info['host'] case final String host) 'On $host', if (lords.isNotEmpty) lords.join(', ')].join(' · ');
  }

  Widget _lords(NetGame net) {
    final room = net.room;
    final game = room?.game;
    final mine = room == null ? 0 : [for (var i = 0; i < room.seats.length; i++) i].where((i) => controllerOf(room, i) == net.me).length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Game ${net.code}', style: tTitle),
        const SizedBox(height: 4),
        Text(
          room == null
              ? 'Connecting…'
              : 'Choose the lords you play on ${Store.deviceName}. A lord the computer plays becomes yours; '
                    'choose yours again to give it back to the computer.',
          style: tMuted,
        ),
        const SizedBox(height: 12),
        if (game != null)
          for (final p in game.players.where((p) => p.alive)) ...[
            TvButton(
              p.name,
              dot: lordFill(p.color),
              sub: playedByIn(net, p.id),
              selected: controllerOf(room!, p.id) == net.me,
              onPressed: () => net.request(controllerOf(room, p.id) == net.me ? Intent.seat(p.id, 'computer') : Intent.seat(p.id, 'me')),
            ),
            const SizedBox(height: 6),
          ]
        else if (room != null)
          const Text('Waiting for the host to start the game.', style: tBody),
        if (_error case final e?) ...[const SizedBox(height: 6), Text(e, style: tBody.copyWith(color: danger))],
        const SizedBox(height: 10),
        TvButton(
          mine == 0 ? 'Watch the game' : 'Play',
          primary: true,
          autofocus: true,
          onPressed: game == null
              ? null
              : () {
                  net.removeListener(_changed);
                  net.onError = null;
                  _net = null;
                  widget.onPlay(net);
                },
        ),
        const SizedBox(height: 6),
        TvButton('Back', onPressed: back),
      ],
    );
  }
}
