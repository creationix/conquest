// One game on this TV: applies actions, lets computer lords take their turns
// at a pace people can follow, and saves after every move. Like the web
// version's GameHost.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../engine/ai.dart';
import '../engine/rules.dart';
import '../engine/types.dart';
import 'perf.dart';
import 'play.dart';
import 'store.dart';

class Session extends ChangeNotifier {
  GameState state;
  Timer? _timer;
  bool _closed = false;

  /// While a menu or announcement is up, the computer waits.
  bool paused = false;

  /// The move a computer lord is about to make, shown on the map while it "thinks".
  Action? considering;

  /// Where the game is saved; none in tests.
  final String? id;

  /// Whether this device plays the computer lords (a network game's host
  /// does that for everyone instead).
  final bool runsComputer;

  /// The record of this game's moves, for a saved game held on this device
  /// (a network game is its host's), if it has them all: see play.dart.
  Play? play;

  Session(this.state, {this.id, this.runsComputer = true}) {
    if (id case final id? when runsComputer) play = Play.of(id, state);
    _schedule();
  }

  /// Whether the people at this screen play this lord (in a network game, the
  /// lords another device plays are not theirs).
  bool controls(int seat) => true;

  /// The code others join with, in a network game.
  String? get onlineCode => null;

  /// Apply an action for a lord at this TV; returns an error message, if any.
  String? dispatch(Action action) {
    if (_closed) return 'Game closed';
    final r = tryApply(state, action);
    if (r.error != null) return r.error;
    play?.add(action, Play.how);
    _set(r.state);
    return null;
  }

  void _set(GameState s) {
    state = s;
    if (id case final id?) Perf.time('save', () => Store.saveGame(id, s));
    if (s.phase == 'over') play?.finish(s);
    notifyListeners();
    _schedule();
  }

  /// A new state from elsewhere (a network game's host).
  @protected
  void replaceState(GameState s) => _set(s);

  void setPaused(bool p) {
    if (paused == p) return;
    paused = p;
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    _consider(null);
    if (_closed || paused || !runsComputer) return;
    final s = state;
    if (s.phase == 'over') return;
    if (!actors(s).any((p) => p >= 0 && s.players[p].ai && s.players[p].alive)) return;
    final pace = (paceFor(s) * (const {'slow': 1.6, 'fast': 0.55}[Store.speed] ?? 1.0)).round();
    // The computer decides now, but first lets the last move sink in, then
    // shows what it is considering for the rest of its pause. No slower than before.
    final show = (pace * 0.5).round();
    _timer = Timer(Duration(milliseconds: show), () {
      final next = Perf.time('ai', () => nextAi(state));
      // A computer lord with nothing it may do: leave it to the people.
      if (next == null || identical(next.after, state)) {
        _timer = null;
        return;
      }
      _consider(next.action);
      _timer = Timer(Duration(milliseconds: pace - show), () {
        _timer = null;
        considering = null;
        play?.add(next.action, 'computer');
        _set(next.after);
      });
    });
  }

  void _consider(Action? a) {
    if (identical(considering, a)) return;
    considering = a;
    if (!_closed) notifyListeners();
  }

  void close() {
    _closed = true;
    _timer?.cancel();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
