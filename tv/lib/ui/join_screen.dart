// Joining a game another device hosts: type its code (a keypad of buttons,
// for a remote or a finger), then choose the lords to play on this device.

import 'package:flutter/widgets.dart' hide Intent;

import '../net/net_game.dart';
import '../net/relay.dart';
import '../net/room.dart';
import '../net/ws_relay.dart';
import 'net_session.dart';
import 'store.dart';
import 'widgets.dart';

class JoinScreen extends StatefulWidget {
  final void Function(NetGame net) onPlay;
  final VoidCallback onBack;
  const JoinScreen({super.key, required this.onPlay, required this.onBack});
  @override
  State<JoinScreen> createState() => JoinScreenState();
}

class JoinScreenState extends State<JoinScreen> {
  String _code = Store.lastCode;
  NetGame? _net;
  bool _joining = false;
  String? _error;

  @override
  void dispose() {
    _net?.removeListener(_changed);
    super.dispose();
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

  Future<void> _join() async {
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final net = await NetGame.join(WsRelay.conquest, Store.deviceId, Store.deviceName, _code);
      if (!mounted) return net.end();
      Store.lastCode = _code;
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
        const SizedBox(height: 4),
        const Text('Type the code shown in the menu of the device hosting the game.', style: tMuted),
        const SizedBox(height: 14),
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
                      child: TvButton(k, autofocus: r == 0 && k == keys.first && _code.isEmpty, onPressed: () => _type(k)),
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
                autofocus: _code.length >= 4,
                onPressed: _code.length >= 4 && !_joining ? _join : null,
              ),
            ),
          ],
        ),
        if (_error case final e?) ...[const SizedBox(height: 10), Text(e, style: tBody.copyWith(color: danger))],
        const SizedBox(height: 10),
        TvButton('Back', onPressed: widget.onBack),
      ],
    );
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
              : 'Choose the lords you play on this ${Store.deviceName}. A lord the computer plays becomes yours; '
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
