// The game on the TV: the map on the left, the prompt for whoever is acting on
// the right. The remote's arrows move a cursor over the map; the land under
// it is the one the prompt is about, and OK on the map jumps to the prompt's
// main button, so most moves are: point, OK, OK.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;

import '../engine/map.dart';
import '../engine/names.dart';
import '../engine/rng.dart' show hashSeed;
import '../engine/rules.dart';
import '../engine/types.dart';
import 'feedback.dart';
import 'icons.dart';
import 'map_view.dart';
import 'perf.dart';
import '../platform/platform.dart' show sendsOnOneTap;
import 'sound.dart';
import 'standings.dart';
import 'rules_view.dart';
import 'net_session.dart';
import 'session.dart';
import 'setup_screen.dart' show levelHelp, settingsRows;
import 'widgets.dart';

const phaseNames = {
  'select': 'Choosing Lands',
  'development': 'Development',
  'production': 'Production',
  'trade': 'Trading',
  'shipment': 'Shipment',
  'conquest': 'Conquest',
  'over': 'Game Over',
};

const _itemLabel = {'city': 'City', 'weapon': 'Weapon', 'boat': 'Boat'};

enum _Focus { map, primary, first }

class _Panel {
  final List<Widget> children;
  final Highlight hl;

  /// OK pressed on the map; by default it jumps to the main button.
  final void Function(int t)? onPick;
  final _Focus focus;

  /// Where the cursor should start, if not near where it was.
  final int? start;

  /// A land (or the water, -1) clicked or tapped on the map: return true to
  /// keep the cursor where it is (a tap on the land a force comes from
  /// chooses that force). Pointing anywhere else starts over.
  final bool Function(int t)? onPoint;
  _Panel(
    this.children, {
    this.hl = const Highlight(),
    this.onPick,
    this.focus = _Focus.map,
    this.start,
    this.onPoint,
    this.choosing = false,
    this.pickOnTap = false,
  });

  /// Choosing a land: pointing previews (the cursor, a mouse's hover, a first
  /// tap) and choosing acts (OK, a click, a second tap).
  final bool choosing;

  /// A single tap opens options without committing an action.
  final bool pickOnTap;
}

typedef _Purchase = ({String key, String label, String sub, String icon, Action action, List<int> marked, int? sea});

class _ForceOption {
  final Force? force;
  final String label;
  final int bonus;
  _ForceOption(this.force, this.label, this.bonus);
}

class _Toast {
  final String text;
  final Color? color;
  final bool error;
  _Toast(this.text, this.color, this.error);
}

class _Banner {
  final String icon, title, sub;
  final Color color;
  _Banner(this.icon, this.title, this.sub, this.color);
}

class GameScreen extends StatefulWidget {
  final Session session;
  final VoidCallback onExit;
  final VoidCallback onRematch;

  /// Host this game online, so others can join from their own devices; the
  /// answer is what went wrong, if anything.
  final Future<String?> Function()? onOnline;
  const GameScreen({super.key, required this.session, required this.onExit, required this.onRematch, this.onOnline});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  final _map = MapController();
  bool _goingOnline = false;
  String? _onlineError;
  final _mapFocus = FocusNode(debugLabel: 'map');
  final _primary = FocusNode(debugLabel: 'primary');
  final _first = FocusNode(debugLabel: 'first');

  /// Holds the panel's buttons, to tell whether focus is among them.
  final _panelFocus = FocusNode(debugLabel: 'panel', canRequestFocus: false, skipTraversal: true);

  /// Where focus belongs while no overlay is up (null while one is). Whatever
  /// happens to the buttons, focus is always on the map or on exactly one of
  /// the panel's buttons: see [_keepFocus].
  _Focus? _want;
  late List<String> _names;
  int _lastEvent = -1;

  // What the prompt is about. Reset whenever the turn changes.
  String _uiKey = '';
  int _cursor = -1;

  /// The action button being previewed (focused, hovered, or tapped once).
  String? _preview;

  /// The land chosen as the target of an attack (OK, a click or a tap on it).
  /// Until then the cursor only looks around.
  int? _aim;

  /// The turn whose cursor has been put on its best target, once per turn.
  String _aimedTurn = '';

  /// Conquest's modes: the menu, 'end' to confirm a pass, 'aim' (the map, to
  /// choose a target), 'info' (the map, to look), 'stock' (the map, to move
  /// the stockpile). With `_aim` set, the attack options (focus in the panel).
  String _mode = 'menu';

  /// Bringing a force: the kind being chosen on the map ('horse', 'weapon',
  /// 'boat'), then the land it comes from while choosing what it carries.
  String? _bring;
  int? _bringFrom;

  /// Steps through a land's defense, one contributing land at a time.
  Timer? _flash;
  int _flashStep = 0;
  int _flashFor = -1;
  bool _flashWanted = false;
  String? _shipKind;
  int? _shipFrom;

  /// Where a shipped piece goes, once chosen, while choosing what it carries.
  int? _shipTo;

  /// Either choice can come first. A null item with a land means the
  /// player tapped the map directly and wants all purchases for that land.
  String? _buildItem;
  String? _returnToItem;
  int? _buildAt;

  /// A land chosen on the map, waiting for "yes, do it" in the panel.
  int? _picked;

  /// "year:seat" of a lord who has just placed a new stockpile (the old one
  /// captured), so it isn't offered to be moved again this turn.
  String? _placedOn;

  /// The harvest being shown, one land at a time, and how many lands have
  /// been shown so far. The game waits for it.
  List<GameEvent>? _harvest;
  var _harvestShown = 0;
  Timer? _harvestTimer;
  bool _carryHorse = false, _carryWeapon = false, _carryCatapult = false;
  int _force = 0;
  int _forceFor = -1;
  int _tradeTo = -1;
  Stock _give = Stock(), _get = Stock();

  String _focusKey = '';
  final List<_Toast> _toasts = [];
  final List<_Banner> _banners = [];
  _Banner? _banner;
  Timer? _bannerTimer;

  // Overlays.
  bool _menu = false, _rules = false, _gameOver = false;

  /// The feedback card, open with this rating chosen (0 for none), and
  /// whether it was opened by rating the game at its end.
  int? _feedback;
  bool _feedbackAtEnd = false;

  /// The rating this game was given at its end, once given, and what became
  /// of it ("Sending…", the thanks); or why it couldn't be sent.
  int? _rated;
  String _ratedNote = '';
  String? _rateError;
  final _playAgain = FocusNode(debugLabel: 'play again');
  String _handoffDone = '';
  int _lastSeat = -1;

  /// The last event each seat has seen (its previous turn), for its recap.
  final Map<int, int> _seenBy = {};

  /// The lord playing at the TV right now (past the hand-off), who sees
  /// everything that happens until their turn is over.
  int? _watching;
  int _openedAt = -1;
  Timer? _gameOverTimer;
  final List<Timer> _timers = [];

  GameState get s => widget.session.state;

  @override
  void initState() {
    super.initState();
    _names = territoryNames(hashSeed(s.settings.seed), s.territories.length);
    _lastEvent = s.log.isEmpty ? -1 : s.log.last.n;
    _openedAt = s.eventCount - 1;
    widget.session.addListener(_onState);
    FocusManager.instance.addListener(_focusChanged);
    Sound.gameOpen(true);
  }

  @override
  void dispose() {
    Sound.gameOpen(false);
    widget.session.removeListener(_onState);
    FocusManager.instance.removeListener(_focusChanged);
    _bannerTimer?.cancel();
    _gameOverTimer?.cancel();
    _flash?.cancel();
    for (final t in _timers) {
      t.cancel();
    }
    _mapFocus.dispose();
    _primary.dispose();
    _first.dispose();
    _panelFocus.dispose();
    _playAgain.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Helpers

  Player _player(int p) => s.players[p];
  Color _color(int p) => p < 0 ? const Color(0xffd9ccab) : lordFill(_player(p).color);
  String _tname(int t) => t >= 0 && t < _names.length ? _names[t] : '?';
  String _lordName(int p) => p < 0 ? 'the locals' : _player(p).name;
  bool _local(int p) => p >= 0 && p < s.players.length && !_player(p).ai && _player(p).alive && widget.session.controls(p);
  int get _humans => s.players.where((p) => p.alive && !p.ai && widget.session.controls(p.id)).length;

  void _onState() {
    final st = s;
    // Whoever was playing saw this happen, up to the end of their turn.
    if (_watching case final w?) _seenBy[w] = st.eventCount - 1;
    final fresh = st.log.where((e) => e.n > _lastEvent).toList();
    if (fresh.isNotEmpty) _lastEvent = fresh.last.n;
    _map.animateEvents(fresh, st);
    _announce(fresh);
    _sound(fresh);
    _showHarvest(fresh);
    _turnHorn();
    final c = widget.session.considering;
    if (c != null && !identical(c, _heard)) {
      if (const {'build', 'ship', 'plan', 'moveStockpile'}.contains(c.type) && !_local(c.player)) Sound.fate();
    }
    _heard = c;
    final act = _acting();
    _watching = act != null && _handoffSeat() == null ? act.seat : null;
    setState(() {});
  }

  /// Production, one land at a time (its "+N" on the map and its good's
  /// sound), before anything else goes on: the computer waits, and so does
  /// the card that passes the remote.
  void _showHarvest(List<LoggedEvent> events) {
    final steps = harvestSteps(events, s.order);
    if (steps.isEmpty) return;
    _harvestTimer?.cancel();
    _harvest = steps;
    _harvestShown = 0;
    widget.session.setPaused(true);
    _harvestNext();
  }

  void _harvestNext() {
    final steps = _harvest;
    if (steps == null || !mounted) return;
    if (_harvestShown >= steps.length) return _harvestDone();
    final e = steps[_harvestShown];
    final good = harvestGood(e)!;
    _map.floatLabel(e.i('territory'), '+${_harvestAmount(e)}', goodColors[good]!, good == 'horses' ? 'horse' : good);
    Sound.play(good, gain: 0.85);
    setState(() => _harvestShown++);
    _harvestTimer = Timer(Duration(milliseconds: harvestStepMs.round()), _harvestNext);
  }

  /// The rest of the harvest at once (OK during the show).
  void _harvestDone() {
    _harvestTimer?.cancel();
    _harvestTimer = null;
    if (!mounted) return;
    setState(() {
      _harvest = null;
      _focusKey = '';
    });
    if (!_menu) widget.session.setPaused(false);
  }

  int _harvestAmount(GameEvent e) => e.kind == 'horse' ? 1 : e.i('amount');

  _Panel _renderHarvest() {
    final steps = _harvest!;
    final shown = steps.take(_harvestShown).toList();
    final now = shown.lastOrNull;
    // Each lord's harvest so far, good by good.
    final totals = <int, Map<String, int>>{};
    for (final e in shown) {
      final t = totals.putIfAbsent(e.i('player'), () => {});
      t[harvestGood(e)!] = (t[harvestGood(e)!] ?? 0) + _harvestAmount(e);
    }
    return _Panel(
      [
        _who(now?.i('player') ?? -1, 'Production', 'The harvest comes in, land by land.'),
        if (now != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                GameIcon(harvestGood(now) == 'horses' ? 'horse' : harvestGood(now)!, size: 34, color: accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_tname(now.i('territory')), style: tTitle),
                      Text(
                        '${_lordName(now.i('player'))} +${_harvestAmount(now)} ${_goodLabel(harvestGood(now)!).toLowerCase()}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: _color(now.i('player'))),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        for (final MapEntry(key: p, value: goods) in totals.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Dot(_color(p)),
                    const SizedBox(width: 8),
                    Text(
                      _lordName(p),
                      style: tSmall.copyWith(color: textColor, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                for (final g in harvestOrder)
                  if (goods[g] case final n?)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GameIcon(g == 'horses' ? 'horse' : g, size: 16, color: muted),
                        const SizedBox(width: 3),
                        Text('$n', style: tSmall.copyWith(color: textColor)),
                      ],
                    ),
              ],
            ),
          ),
        _gap(10),
        TvButton('Skip ahead', focusNode: _primary, onPressed: _harvestDone),
      ],
      hl: Highlight(selected: [if (now != null) now.i('territory')]),
      focus: _Focus.primary,
    );
  }

  String _goodLabel(String good) => const {'gold': 'Gold', 'iron': 'Iron', 'coal': 'Coal', 'timber': 'Timber', 'horses': 'Horses'}[good] ?? good;

  /// Sounds for what just happened, in step with the map's animations
  /// (`MapController.animateEvents` spaces battles 900 ms apart, harvests 90 ms).
  ///
  /// People's moves sound in full. The computer moves quickly, so its routine
  /// moves (claims, weapons, boats, shipments, trades among themselves) are
  /// silent, and only what matters is heard, quieter: a city, a battle's
  /// outcome (with drums only if a person is in the fight), a lord falling.
  void _sound(List<LoggedEvent> events) {
    var delay = 0.0;
    bool person(int p) => _local(p);
    for (final le in events) {
      final e = le.event;
      // The harvest sounds land by land, with its show.
      if (harvestGood(e) != null) continue;
      switch (e.kind) {
        case 'pick':
          if (person(e.i('player'))) Sound.play('claim', delayMs: delay);
        case 'stockpile':
          if (person(e.i('player'))) Sound.play('stockpile', delayMs: delay);
        case 'catapult':
          Sound.play('build', delayMs: delay);
        case 'build':
          final p = e.i('player'), item = e.s('item');
          if (person(p)) Sound.play(item == 'city' ? 'build' : (item == 'weapon' ? 'weapon' : 'boat'), delayMs: delay, duck: item == 'city');
        case 'ship':
          final kind = e.move!.kind;
          if (person(e.i('player'))) Sound.play(kind == 'stockpile' ? 'stockpile' : (kind == 'boat' ? 'boat' : 'march'), delayMs: delay);
        case 'trade':
          if (person(e.i('from')) || person(e.i('to'))) Sound.play('trade', gain: 0.9);
        case 'offer':
          if (person(e.i('to')) && !person(e.i('from'))) Sound.play('offer');
        case 'shot':
          Sound.play('repelled', delayMs: delay + 780, gain: 0.7);
          delay += 1100;
        case 'battle':
          // One sound per battle: the attack won, an upbeat march; it failed, the sad chord.
          if (e.b('won')) {
            Sound.battleWon(delayMs: delay + 200);
          } else {
            Sound.play('repelled', delayMs: delay + 200, duck: true);
          }
          delay += 900;
        case 'year':
          Sound.play('year', gain: 0.9, delayMs: delay, duck: true);
        case 'phase':
          if (e.b('skipped')) Sound.play('skipped', delayMs: delay, duck: true);
        case 'eliminated':
          Sound.play('eliminated', gain: person(e.i('player')) ? 1 : 0.7, delayMs: delay + 600, duck: true);
        case 'win':
          // Every land turns to the winner, slowly, to Bach.
          Sound.playMusic('prelude', gain: 0.7, delayMs: delay + 400);
      }
    }
  }

  String _hornFor = '';
  Action? _heard;

  /// A horn call when the remote passes to someone (or, with one person
  /// playing, when their turn to attack comes round).
  void _turnHorn() {
    final act = _acting();
    if (act == null || act.role != 'main' || !_local(act.seat)) return;
    final key = '${s.phase}:${s.year}:${act.seat}';
    if (key == _hornFor) return;
    // Choosing lands goes round too quickly for a horn on every turn.
    if (s.phase != 'select' && _humans >= 2 ? act.seat != _lastSeat : s.phase == 'conquest') Sound.play('turn', gain: 0.8, delayMs: 300);
    _hornFor = key;
  }

  void _toast(String text, {int player = -1, bool error = false}) {
    if (error) Sound.play('error');
    final t = _Toast(text, player >= 0 ? _color(player) : null, error);
    setState(() {
      _toasts.add(t);
      while (_toasts.length > 3) {
        _toasts.removeAt(0);
      }
    });
    _timers.add(
      Timer(const Duration(milliseconds: 4200), () {
        if (mounted) setState(() => _toasts.remove(t));
      }),
    );
  }

  void _showBanner(String icon, String title, String sub, {int player = -1}) {
    _banners.add(_Banner(icon, title, sub, player >= 0 ? _color(player) : accent));
    if (_bannerTimer == null) _nextBanner();
  }

  void _nextBanner() {
    if (_banners.isEmpty) {
      _bannerTimer = null;
      setState(() => _banner = null);
      return;
    }
    setState(() => _banner = _banners.removeAt(0));
    _bannerTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) _nextBanner();
    });
  }

  void _announce(List<LoggedEvent> events) {
    for (final le in events) {
      final e = le.event;
      switch (e.kind) {
        case 'year':
          _showBanner('bell', 'Year ${e.i('year')}', 'The seasons turn.');
        case 'phase':
          if (e.b('skipped')) {
            final why = {
              'production': ('timber', 'A hard winter', 'No production this year.'),
              'trade': ('trade', 'The roads are closed', 'No trading this year.'),
              'shipment': ('boat', 'Storms at sea', 'No shipments this year.'),
            }[e.s('phase')];
            if (why != null) _showBanner(why.$1, why.$2, why.$3);
          }
        case 'deal':
          _toast('The lands have been dealt out.');
        case 'catapult':
          _toast('${_lordName(e.i('player'))} built a catapult${e['territory'] == null ? '' : ' in ${_tname(e.i('territory'))}'}', player: e.i('player'));
        case 'build':
          _toast('${_lordName(e.i('player'))} built a ${_itemLabel[e.s('item')]!.toLowerCase()} in ${_tname(e.i('territory'))}', player: e.i('player'));
        case 'trade':
          if (_local(e.i('from'))) {
            _give = Stock();
            _get = Stock();
          }
          _toast('${_lordName(e.i('from'))} and ${_lordName(e.i('to'))} made a trade', player: e.i('from'));
        case 'offer':
          if (_local(e.i('to')) && !_local(e.i('from'))) {
            _toast(
              '${_lordName(e.i('from'))} offers ${_lordName(e.i('to'))} ${stockText(e.stock('give')!)} for ${stockText(e.stock('get')!)}',
              player: e.i('from'),
            );
          }
        case 'declined':
          if (_local(e.i('from')) || _local(e.i('to'))) _toast('${_lordName(e.i('to'))} turned down ${_lordName(e.i('from'))}\'s offer', player: e.i('to'));
        case 'ship':
          final m = e.move!;
          _toast(
            m.kind == 'stockpile' ? '${_lordName(e.i('player'))} moved their stockpile' : '${_lordName(e.i('player'))} moved a ${m.kind} to ${_tname(m.to)}',
            player: e.i('player'),
          );
        case 'shot':
          _toast("${_lordName(e.i('player'))} destroyed ${_lordName(e.i('defender'))}'s ${e.s('item')} in ${_tname(e.i('target'))}", player: e.i('player'));
        case 'battle':
          final a = _lordName(e.i('attacker'));
          final d = _lordName(e.i('defender'));
          final odds = e['odds'] as double;
          final detail = '${e.i('attack')} vs ${e.i('defense')}${odds > 0 && odds < 1 ? ', ${(odds * 100).round()}% odds' : ''}';
          if (e.b('won')) {
            _toast('$a conquered ${_tname(e.i('target'))} from $d ($detail)', player: e.i('attacker'));
          } else {
            _toast('$d held ${_tname(e.i('target'))} against $a ($detail)', player: math.max(e.i('defender'), 0));
          }
          final looted = e.stock('looted');
          if (looted != null) {
            _showBanner(
              'stockpile',
              'Stockpile captured!',
              '$a seized $d\'s treasure${looted.isEmpty ? '' : ': ${stockText(looted)}'}.',
              player: e.i('attacker'),
            );
          }
        case 'eliminated':
          _showBanner('shield', '${_lordName(e.i('player'))} is defeated', 'Driven from the map.', player: e.i('player'));
        case 'pass':
          final reason = e.s('reason') ?? '';
          if (reason.isNotEmpty && reason != 'no shipment') {
            _toast(reason, player: e.i('player'));
          } else if (reason.isEmpty && e['target'] != null && !_local(e.i('player'))) {
            _toast('${_lordName(e.i('player'))} called off the attack on ${_tname(e.i('target'))}', player: e.i('player'));
          }
        case 'win':
          final sweep = _map.celebrate(s, e.i('player'));
          _gameOverTimer?.cancel();
          _gameOverTimer = Timer(Duration(milliseconds: math.max(5500, sweep.round() + 2500)), () {
            if (mounted) setState(() => _gameOver = true);
          });
      }
    }
  }

  void _act(Action a) {
    final err = widget.session.dispatch(a);
    if (err != null) _toast(err, error: true);
  }

  // ---------------------------------------------------------------------------
  // Who is acting at this TV?

  ({int seat, String role})? _acting() {
    if (s.phase == 'over') return null;
    if (s.phase == 'production') {
      final seat = s.placing.where(_local).firstOrNull;
      return seat == null ? null : (seat: seat, role: 'place');
    }
    final now = currentPlayer(s);
    if (_local(now) && needsStockpile(s, now)) return (seat: now, role: 'place');
    final plan = s.conquest.plan;
    if (s.phase == 'conquest' && plan != null && !_local(now)) {
      final ally = plan.allies.where((a) => a.side == null && _local(a.player)).firstOrNull;
      if (ally != null) return (seat: ally.player, role: 'ally');
    }
    if (s.phase == 'trade') {
      final seat = s.players.where((p) => _local(p.id) && !s.trade.ready.contains(p.id)).firstOrNull;
      return seat == null ? null : (seat: seat.id, role: 'trade');
    }
    return _local(now) ? (seat: now, role: 'main') : null;
  }

  void _resetUi(String key) {
    if (key == _uiKey) return;
    _uiKey = key;
    _preview = null;
    _aim = null;
    _mode = 'menu';
    _bring = null;
    _bringFrom = null;
    _shipKind = null;
    _shipFrom = null;
    _shipTo = null;
    _buildItem = null;
    _returnToItem = null;
    _buildAt = null;
    _picked = null;
    _carryHorse = false;
    _carryWeapon = false;
    _carryCatapult = false;
    _force = 0;
    if (key.split(':').first != 'trade') {
      _give = Stock();
      _get = Stock();
    }
  }

  // ---------------------------------------------------------------------------
  // Focus

  void _focusChanged() => WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocus());

  /// Puts focus back where it belongs when it has gone nowhere: the button it
  /// was on went away, or a node asked for was never built.
  void _keepFocus() {
    final want = _want;
    if (!mounted || want == null) return;
    if (_mapFocus.hasFocus || _panelFocus.hasFocus) return;
    // Focus is somewhere else in the app (a prompt over the game): leave it.
    final now = FocusManager.instance.primaryFocus;
    if (now != null && now is! FocusScopeNode && now.context?.mounted == true) return;
    _focusIn(want);
  }

  /// Focus the map, or the panel's main (or first) button; failing those,
  /// whatever the panel can focus first.
  void _focusIn(_Focus where) {
    if (where == _Focus.map && _mapFocus.context != null && _mapFocus.canRequestFocus) {
      _mapFocus.requestFocus();
      return;
    }
    final order = where == _Focus.first ? [_first, _primary] : [_primary, _first];
    for (final n in order) {
      if (n.context != null && n.canRequestFocus) return n.requestFocus();
    }
    for (final n in _panelFocus.traversalDescendants) {
      if (n.context != null && n.canRequestFocus) return n.requestFocus();
    }
    if (_mapFocus.context != null) _mapFocus.requestFocus();
  }

  void _scheduleFocus(String key, _Focus where, Set<int>? selectable, int? start) {
    if (key == _focusKey) return;
    _focusKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (where) {
        case _Focus.map:
          if (start != null && start >= 0) {
            setState(() => _cursor = start);
          } else if (selectable != null && selectable.isNotEmpty && !selectable.contains(_cursor)) {
            setState(() => _cursor = _nearest(_cursor, selectable));
          }
          _focusIn(_Focus.map);
        case _Focus.primary || _Focus.first:
          _focusIn(where);
      }
    });
  }

  Offset _anchor(int t) {
    final info = analyze(s.map);
    final (x, y) = cellXY(s.map, info.territories[t].anchor);
    return Offset(x.toDouble(), y.toDouble());
  }

  /// The land in `pool` nearest the cursor (or the map's center).
  int _nearest(int from, Set<int> pool) {
    final origin = from >= 0 ? _anchor(from) : Offset(s.map.width / 2, s.map.height / 2);
    var best = -1;
    var bestD = double.infinity;
    for (final t in pool) {
      final d = (_anchor(t) - origin).distance;
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }

  void _focusPrimary() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _focusIn(_Focus.primary);
  });

  // ---------------------------------------------------------------------------
  // Back button

  void _back() {
    setState(() {
      if (_feedback != null) {
        _feedback = null;
        return;
      }
      if (_rules) {
        _rules = false;
        return;
      }
      if (_menu) {
        _menu = false;
        widget.session.setPaused(false);
        return;
      }
      if (s.phase == 'over') {
        _gameOver = true;
        return;
      }
      if (_picked != null) {
        _picked = null;
        return;
      }
      if (_shipBack()) return;
      if (_buildBack()) return;
      if (_conquestBack()) return;
      if (!_mapFocus.hasFocus && _handoffSeat() == null && !_conquestMenu) {
        _mapFocus.requestFocus();
        return;
      }
      _menu = true;
      widget.session.setPaused(true);
    });
  }

  /// The conquest menu is showing (the map takes no focus then).
  bool get _conquestMenu =>
      _acting()?.role == 'main' &&
      ((s.phase == 'conquest' && s.conquest.plan == null && _mode == 'menu' && _aim == null) ||
          (s.phase == 'shipment' && _shipKind == null) ||
          (s.phase == 'development' && _buildItem == null && _buildAt == null));

  /// Back in shipment: one step at a time, to the menu.
  bool _shipBack() {
    if (s.phase != 'shipment' || _acting()?.role != 'main') return false;
    if (_shipTo != null) {
      _shipTo = null;
    } else if (_shipFrom != null) {
      _shipFrom = null;
    } else if (_shipKind != null) {
      _shipKind = null;
    } else {
      return false;
    }
    return true;
  }

  /// Retrace the path used to reach the purchase options.
  bool _buildBack() {
    if (s.phase != 'development' || _acting()?.role != 'main') return false;
    if (_buildAt != null) {
      _buildAt = null;
      _preview = null;
      return true;
    }
    if (_buildItem != null) {
      _returnToItem = _buildItem;
      _buildItem = null;
      return true;
    }
    return false;
  }

  /// Back in conquest: from the attack options to the map, from the map to the menu.
  bool _conquestBack() {
    if (s.phase != 'conquest' || s.conquest.plan != null || _acting()?.role != 'main') return false;
    if (_bringFrom != null) {
      _bringFrom = null;
      return true;
    }
    if (_bring != null) {
      _bring = null;
      return true;
    }
    if (_aim != null) {
      _aim = null;
      _mode = 'aim';
      return true;
    }
    if (_mode != 'menu') {
      _mode = 'menu';
      return true;
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Build

  @override
  Widget build(BuildContext context) {
    final act = _acting();
    _resetUi(act == null ? 'none:${s.phase}' : '${s.phase}:${s.year}:${s.turn}:${act.seat}:${act.role}');
    final handoff = _handoffSeat();
    if (perfLog) Perf.label = '${s.phase} y${s.year}';
    _flashWanted = false;
    final panel = _harvest != null
        ? _renderHarvest()
        : handoff != null || act == null
        ? _renderWaiting(recapFor: handoff?.$1)
        : _renderPanel(act.seat, act.role);
    if (!_flashWanted && _flash != null) _stopFlashing();
    final overlay = _rules || _menu || _feedback != null || (_gameOver && s.phase == 'over') || handoff != null;
    _want = overlay ? null : panel.focus;
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocus());
    if (!overlay) {
      final plan = s.conquest.plan;
      _mapFocus.canRequestFocus = panel.focus == _Focus.map;
      _scheduleFocus(
        '$_uiKey:${panel.focus}:$_shipKind:$_shipFrom:$_shipTo:$_buildItem:$_buildAt:$_picked:$_mode:$_bring:$_bringFrom:$_force:$_aim:${plan?.target}:${plan?.allies.where((a) => a.side == null).length}',
        panel.focus,
        panel.hl.selectable,
        panel.start,
      );
    } else {
      _focusKey = 'overlay';
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.backspace): _BackIntent(),
          SingleActivator(LogicalKeyboardKey.gameButtonB): _BackIntent(),
        },
        child: Actions(
          actions: {_BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) => _back())},
          child: Stack(
            children: [
              ExcludeFocus(
                excluding: overlay,
                child: isPortrait(context)
                    // Held upright: the map above, the panel under it.
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // As tall as the map needs (with its bars), the panel the rest.
                            SizedBox(height: _portraitMapHeight(), child: _mapArea(panel)),
                            const SizedBox(height: 8),
                            Expanded(child: _panelBox(panel.children)),
                          ],
                        ),
                      )
                    : Padding(
                        padding: MediaQuery.sizeOf(context).height < 540 ? const EdgeInsets.all(6) : const EdgeInsets.fromLTRB(22, 12, 22, 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: Perf.count('mapArea', _mapArea(panel))),
                            const SizedBox(width: 12),
                            SizedBox(width: 262, child: Perf.count('panel', _panelBox(panel.children))),
                          ],
                        ),
                      ),
              ),
              if (_banner != null) Perf.count('banner', _bannerView(_banner!)),
              if (handoff != null) _handoffView(handoff.$1, handoff.$2),
              if (_gameOver && s.phase == 'over' && !_menu && _feedback == null) _gameOverView(),
              if (_menu && !_rules && _feedback == null) _menuView(),
              if (_feedback != null) _feedbackView(),
              if (_rules) RulesView(settings: s.settings, lords: s.players.where((p) => p.alive).length, onClose: () => setState(() => _rules = false)),
            ],
          ),
        ),
      ),
    );
  }

  /// Held upright: the map's own shape at the screen's width, its bars above
  /// and below, and never more than about two thirds of the screen.
  double _portraitMapHeight() {
    final size = MediaQuery.sizeOf(context);
    final map = (size.width - 20) * s.map.height / s.map.width;
    return math.min(size.height * 0.62, map + 128);
  }

  Widget _mapArea(_Panel panel) {
    final hl = panel.hl, onPick = panel.onPick;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Perf.count('topBar', _topBar()),
        const SizedBox(height: 6),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: MapView(
                  state: s,
                  highlight: hl,
                  controller: _map,
                  cursor: _cursor,
                  focusNode: _mapFocus,
                  hoverPoints: panel.choosing,
                  pickOnTap: panel.pickOnTap,
                  onCursor: (t) {
                    if (InputMode.keyboard.value) Sound.tick();
                    if (panel.onPoint?.call(t) ?? false) return;
                    // An attack waiting on allies is called off by pointing elsewhere
                    // (another land starts a new one, the water just clears it).
                    final plan = s.conquest.plan, act = _acting();
                    if (plan != null && t != plan.target && act?.role == 'main' && act?.seat == currentPlayer(s)) {
                      _act(Action('cancel', act!.seat));
                    }
                    setState(() => _cursor = t);
                  },
                  onPick: (t) {
                    if (onPick != null) {
                      onPick(t);
                    } else {
                      _focusPrimary();
                    }
                  },
                ),
              ),
              Positioned(left: 0, top: 0, right: 40, child: _toastList()),
            ],
          ),
        ),
        const SizedBox(height: 4),
        // One line about the land under the cursor, always the same height so the map never jumps.
        SizedBox(height: 28, child: _cursor >= 0 ? _infoStrip(_cursor) : null),
      ],
    );
  }

  Widget _topBar() {
    final cur = currentPlayer(s);
    final phases = [
      if (s.year > 1) 'development',
      'production',
      if (s.settings.level > 1 && s.players.where((p) => p.alive).length >= 3) 'trade',
      'shipment',
      'conquest',
    ];
    // While the harvest is shown, it is still production here.
    final phase = _harvest != null ? 'production' : s.phase;
    final roster = Align(
      alignment: isPortrait(context) ? Alignment.centerLeft : Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            // In turn order (it shifts by one each year), so the highlight walks left to right.
            for (final id in [
              ...s.order,
              for (final p in s.players)
                if (!s.order.contains(p.id)) p.id,
            ])
              _rosterChip(s.players[id], id == cur || (s.phase == 'production' && s.placing.contains(id))),
          ],
        ),
      ),
    );
    final menu = ValueListenableBuilder<bool>(
      valueListenable: InputMode.keyboard,
      builder: (context, keys, _) => keys
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(left: 8),
              child: TvButton(
                'Menu',
                icon: 'menu',
                expand: false,
                onPressed: () => setState(() {
                  _menu = true;
                  widget.session.setPaused(true);
                }),
              ),
            ),
    );
    if (isPortrait(context)) {
      // Held upright: the lords get a row of their own, under the phase.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.phase == 'select' ? 'Before year 1' : 'Year ${s.year}', style: tSmall),
                  Text(
                    phaseNames[phase]!,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: accent),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              if (s.phase != 'select' && s.phase != 'over')
                Row(
                  children: [
                    for (final p in phases)
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p == phase ? accent : (phases.indexOf(p) < phases.indexOf(phase) ? muted : chip),
                        ),
                      ),
                  ],
                ),

              const Spacer(),
              menu,
            ],
          ),
          const SizedBox(height: 6),
          roster,
        ],
      );
    }
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.phase == 'select' ? 'Before year 1' : 'Year ${s.year}', style: tSmall),
            Text(
              phaseNames[phase]!,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: accent),
            ),
          ],
        ),
        const SizedBox(width: 10),
        if (MediaQuery.sizeOf(context).height >= 540 && s.phase != 'select' && s.phase != 'over')
          Row(
            children: [
              for (final p in phases)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: p == phase ? accent : (phases.indexOf(p) < phases.indexOf(phase) ? muted : chip)),
                ),
            ],
          ),

        const SizedBox(width: 14),
        // With more than four lords only the acting lord's chip is named (the panel names them too).
        Expanded(child: roster),
        menu,
      ],
    );
  }

  Widget _rosterChip(Player p, bool acting) {
    final compact = MediaQuery.sizeOf(context).shortestSide < 540;
    final crowded = compact && s.players.length > 4;
    return Opacity(
      opacity: p.alive ? 1 : 0.4,
      child: Container(
        margin: EdgeInsets.only(left: compact ? 3 : 6),
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8, vertical: 4),
        decoration: BoxDecoration(
          color: acting ? lordDark(p.color) : chip.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: acting ? lordFill(p.color) : const Color(0x00000000), width: 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Dot(lordFill(p.color)),
            const SizedBox(width: 5),
            if (compact ? !crowded && (acting || s.players.length <= 3) : acting || s.players.length <= 4)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textColor),
                ),
              ),
            if (!compact && p.ai && s.players.length <= 4) ...[const SizedBox(width: 3), const GameIcon('computer', size: 13, color: muted)],
            const SizedBox(width: 6),
            GameIcon(s.settings.domination ? 'shield' : 'city', size: 13, color: accent),
            Text(
              '${s.settings.domination ? territoriesOf(s, p.id).length : cityCount(s, p.id)}',
              style: const TextStyle(fontSize: 13, color: textColor, fontWeight: FontWeight.w700),
            ),
            if (!crowded) ...[
              const SizedBox(width: 5),
              GameIcon(s.settings.domination ? 'city' : 'shield', size: 12, color: muted),
              Text('${s.settings.domination ? cityCount(s, p.id) : territoriesOf(s, p.id).length}', style: const TextStyle(fontSize: 13, color: muted)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _toastList() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final t in _toasts)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: t.error ? const Color(0xf0702020) : const Color(0xe0081820), borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t.color != null) ...[Dot(t.color!, size: 10), const SizedBox(width: 6)],
              Flexible(
                child: Text(t.text, style: const TextStyle(fontSize: 13.5, color: textColor)),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _infoStrip(int t) {
    final ts = s.territories[t];
    final bits = <Widget>[];
    void add(String icon, String text, [Color color = textColor]) => bits.addAll([
      const SizedBox(width: 12),
      GameIcon(icon, size: 15, color: color),
      const SizedBox(width: 3),
      Text(text, style: const TextStyle(fontSize: 13, color: textColor)),
    ]);
    if (ts.site != null) add(ts.site!, goodLabels[ts.site]! + (isDoubled(s, t) ? ' ×2' : ''), goodColors[ts.site]!);
    if (ts.city) add('city', 'City', accent);
    if (ts.catapult) add('catapult', 'Catapult');
    if (ts.weapon) add('weapon', 'Weapon');
    if (ts.horse) add('horse', 'Horse');
    if (ts.boats.isNotEmpty) add('boat', ts.boats.length > 1 ? '${ts.boats.length} boats' : 'Boat');
    if (ts.owner >= 0 && _player(ts.owner).stockpile == t) add('stockpile', 'Stockpile (${_player(ts.owner).stock.total})', accent);
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            Dot(_color(ts.owner)),
            const SizedBox(width: 6),
            Text(
              _tname(t),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textColor),
            ),
            const SizedBox(width: 6),
            Text(ts.owner < 0 ? 'unclaimed' : _player(ts.owner).name, style: tSmall),
            const SizedBox(width: 12),
            const GameIcon('shield', size: 14, color: muted),
            Text(
              ' ${defense(s, t)}',
              style: const TextStyle(fontSize: 13, color: textColor, fontWeight: FontWeight.w700),
            ),
            ...bits,
          ],
        ),
      ),
    );
  }

  Widget _panelBox(List<Widget> children) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: isPortrait(context) ? 1.15 : 0.88,
    minScaleFactor: isPortrait(context) ? 1 : 0.88,
    child: Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff163947), panel], stops: [0, .55]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line),
      ),
      child: FocusTraversalGroup(
        child: Focus(
          focusNode: _panelFocus,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ),
    ),
  );

  // ---------------------------------------------------------------------------
  // Prompts

  Widget _who(int seat, String title, [String? sub]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Dot(_color(seat), size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: tTitle)),
          ],
        ),
        if (sub != null) ...[const SizedBox(height: 6), Text(sub, style: tMuted)],
      ],
    ),
  );

  Widget _gap([double h = 8]) => SizedBox(height: h);
  Widget _p(String text, [TextStyle style = tMuted]) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: style),
  );
  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: Text(text.toUpperCase(), style: tSmall.copyWith(letterSpacing: 1)),
  );

  Widget _stockLine(int seat) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        const GameIcon('stockpile', size: 18, color: accent),
        const SizedBox(width: 8),
        StockView(_player(seat).stock),
      ],
    ),
  );

  /// What a decision about this land needs: owner, resource, pieces,
  /// defense, and what borders it.
  Widget _landCard(int t, int seat) {
    final ts = s.territories[t];
    final ns = neighbors(s, t);
    final mine = ns.where((n) => s.territories[n].owner == seat).length;
    final enemy = ns.where((n) => s.territories[n].owner >= 0 && s.territories[n].owner != seat).length;
    final bits = [
      ts.site != null ? goodLabels[ts.site]! + (isDoubled(s, t) ? ' ×2' : '') : 'no resource',
      if (ts.city) 'city',
      if (ts.catapult) 'catapult',
      if (ts.weapon) 'weapon',
      if (ts.horse) 'horse',
      if (ts.boats.isNotEmpty) ts.boats.length > 1 ? '${ts.boats.length} boats' : 'boat',
      if (ts.owner >= 0 && _player(ts.owner).stockpile == t) 'stockpile',
      'defense ${defense(s, t)}',
    ];
    final borders = [if (mine > 0) 'next to $mine of yours', if (enemy > 0) 'next to $enemy enemy ${enemy == 1 ? 'land' : 'lands'}'];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: chip.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Dot(_color(ts.owner)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _tname(t),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textColor),
                ),
              ),
              const SizedBox(width: 6),
              Text(ts.owner < 0 ? 'unclaimed' : (ts.owner == seat ? 'yours' : _lordName(ts.owner)), style: tSmall),
            ],
          ),
          const SizedBox(height: 3),
          Text(bits.join(' · '), style: tSmall.copyWith(color: textColor)),
          if (borders.isNotEmpty) Text(borders.join(', '), style: tSmall),
        ],
      ),
    );
  }

  /// Where a land's defense comes from: each land that adds to it, what it
  /// adds and why. The land itself first.
  List<(int, int, String)> _defenseParts(int t) {
    final ts = s.territories[t];
    if (ts.owner < 0) {
      return [
        (t, 1, 'the land itself'),
        for (final n in neighbors(s, t))
          if (s.territories[n].owner < 0) (n, 1, 'unclaimed next door'),
      ];
    }
    String units(TerritoryState x, {bool boats = false}) =>
        [if (x.horse) 'horse 1', if (x.city) 'city 2', if (x.weapon) 'weapon 3', if (boats && x.boats.isNotEmpty) 'boats ${2 * x.boats.length}'].join(' + ');
    final own = units(ts, boats: true);
    return [
      (t, 1 + unitPoints(ts) + 2 * ts.boats.length, own.isEmpty ? 'the land 1' : 'the land 1 + $own'),
      for (final n in neighbors(s, t))
        if (s.territories[n].owner == ts.owner)
          (n, 1 + unitPoints(s.territories[n]), units(s.territories[n]).isEmpty ? 'touching 1' : 'touching 1 + ${units(s.territories[n])}'),
    ];
  }

  /// A land's defense, line by line; the line being shown on the map is lit.
  Widget _defenseView(int t, List<(int, int, String)> parts, int step) {
    final total = parts.fold<int>(0, (n, x) => n + x.$2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('DEFENSE $total', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 4),
        for (var i = 0; i < parts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '+${parts[i].$2}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: i == step ? accent : textColor),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${_tname(parts[i].$1)}: ${parts[i].$3}',
                    overflow: TextOverflow.ellipsis,
                    style: i == step ? tSmall.copyWith(color: accent, fontWeight: FontWeight.w700) : tSmall,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Keeps the defense walk-through stepping while it is shown.
  void _flashing(int t, int count) {
    _flashWanted = true;
    if (_flashFor != t) {
      _flashFor = t;
      _flashStep = 0;
    }
    if (_flash != null) return;
    _flash = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (!mounted) return;
      setState(() => _flashStep++);
    });
  }

  void _stopFlashing() {
    _flash?.cancel();
    _flash = null;
    _flashFor = -1;
  }

  /// Choosing a land on the map, the same way for every input: pointing
  /// previews it (the remote's cursor, a mouse's hover, a first tap) and
  /// choosing does it (OK, a click, a second tap, or the button). With the
  /// remote the panel holds no buttons, so the focus stays on the map.
  _Panel _pickPanel(
    int seat, {
    required String title,
    required Set<int> lands,
    required String Function(int t) confirm,
    required void Function(int t) onChoose,
    String? hint,
    List<Widget> Function(int t)? preview,
    Highlight Function(int? t)? hl,
    VoidCallback? onBack,
    int? start,
    bool Function(int t)? confirmFirst,
    List<Widget> Function(int t)? alternatives,
    String? cancelLabel,
    VoidCallback? onCancel,
    List<Widget> header = const [],
  }) {
    // Choosing a land for something that can't be taken back: the panel asks
    // first, with ways out, so exploring the map and pressing OK never acts.
    final picked = _picked;
    if (confirmFirst != null && picked != null && lands.contains(picked)) {
      return _Panel(
        [
          _who(seat, title, hint),
          ...header,
          _landCard(picked, seat),
          if (preview != null) ...preview(picked),
          _gap(6),
          TvButton(
            confirm(picked),
            primary: true,
            focusNode: _primary,
            onPressed: () {
              setState(() => _picked = null);
              onChoose(picked);
            },
          ),
          if (alternatives != null) ...alternatives(picked),
          _gap(),
          TvButton('Choose another land', onPressed: () => setState(() => _picked = null)),
          if (onCancel != null) ...[
            _gap(),
            TvButton(
              cancelLabel ?? 'Cancel',
              onPressed: () {
                setState(() => _picked = null);
                onCancel();
              },
            ),
          ],
        ],
        hl: hl?.call(picked) ?? Highlight(selectable: lands, selected: [picked]),
        focus: _Focus.primary,
      );
    }
    void choose(int t) {
      if (confirmFirst?.call(t) ?? false) {
        setState(() => _picked = t);
      } else {
        onChoose(t);
      }
    }

    final under = _cursor >= 0 ? _cursor : null;
    final ok = under != null && lands.contains(under);
    final keys = InputMode.keyboard.value;
    final how = keys
        ? 'Move the cursor to compare, OK to choose${onBack != null ? ', Back to return' : ''}.'
        : InputMode.touch.value
        ? 'Tap a land to see it, again to choose.'
        : 'Point at a land to see it, click to choose.';
    return _Panel(
      [
        _who(seat, title, hint == null ? how : '$hint $how'),
        ...header,
        if (under != null) _landCard(under, seat),
        if (ok && preview != null) ...preview(under),
        if (!keys) ...[
          _gap(6),
          TvButton(ok ? confirm(under) : confirm(-1), primary: true, onPressed: ok ? () => choose(under) : null),
          if (onBack != null) ...[_gap(), TvButton('Back', onPressed: onBack)],
        ],
      ],
      hl: hl?.call(ok ? under : null) ?? Highlight(selectable: lands, selected: [if (ok) under]),
      focus: _Focus.map,
      choosing: true,
      start: start,
      onPick: (t) {
        if (lands.contains(t)) choose(t);
      },
      onPoint: (t) {
        // A click or tap on the water goes back a step (the remote's
        // crosshair just passes over it).
        if (t < 0 && onBack != null && !InputMode.keyboard.value) onBack();
        return false;
      },
    );
  }

  /// A land's defense, step by step on the map: the panel lines and the lands
  /// to light up now.
  (Widget, List<int>) _defenseWalk(int t) {
    final parts = _defenseParts(t);
    _flashing(t, parts.length);
    final step = _flashStep % (parts.length + 1);
    return (_defenseView(t, parts, step), step < parts.length ? [parts[step].$1] : [for (final x in parts) x.$1]);
  }

  /// What attacking a land would mean, for pointing at it: defense, your
  /// attack (with what you could bring), and the odds, as a range when
  /// neighbors will choose a side.
  Widget _attackStats(int seat, int t) {
    final pv = previewAttack(s, seat, t, null);
    var bestAtt = pv.possible ? pv.attack : 0;
    for (final o in _forceOptions(seat, t)) {
      final x = previewAttack(s, seat, t, o.force);
      if (x.possible) bestAtt = math.max(bestAtt, x.attack);
    }
    final def = defense(s, t);
    final sum = pv.allies.fold<int>(0, (n, a) => n + a.strength);
    String pct(int a, int d) => '${(oddsFor(s.settings.chance, a, d) * 100).round()}%';
    final base = pv.possible ? pv.attack : 0;
    final low = sum > 0 ? pct(base, def + sum) : pct(base, def);
    final high = sum > 0 ? pct(bestAtt + sum, def) : pct(bestAtt, def);
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(child: Text(k, style: tSmall)),
          Text(
            v,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textColor),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row('Defense', '$def'),
        row('Your attack', bestAtt > base ? '$base, up to $bestAtt with forces' : '$base'),
        if (sum > 0) row('Neighbors who choose', '${pv.allies.map((a) => _lordName(a.player)).join(', ')} (+$sum)'),
        row('Odds', low == high ? low : '$low to $high'),
      ],
    );
  }

  /// Each land's defense, as map labels.
  Map<int, String> _defenseLabels(Iterable<int> lands) => {for (final t in lands) t: '${defense(s, t)}'};

  _Panel _renderPanel(int seat, String role) {
    switch (role) {
      case 'place':
        return _renderPlace(seat);
      case 'ally':
        return _renderAlly(seat);
      case 'trade':
        return _renderTrade(seat);
    }
    switch (s.phase) {
      case 'select':
        return _renderSelect(seat);
      case 'development':
        return _renderDevelop(seat);
      case 'shipment':
        return _renderShip(seat);
      case 'conquest':
        return _renderConquest(seat);
    }
    return _renderWaiting();
  }

  /// What a computer lord is weighing up, drawn on the map (not in the panel)
  /// for the moment before it moves: the land it eyes, the arrow of its attack
  /// or shipment.
  Highlight? _considered() {
    final a = widget.session.considering;
    if (a == null || a.player < 0 || a.player >= s.players.length) return null;
    final color = _color(a.player);
    switch (a.type) {
      case 'pick':
      case 'placeStockpile':
      case 'moveStockpile':
      case 'build':
        return a.territory == null ? null : Highlight(selected: [a.territory!], tint: color);
      case 'ship':
        final m = a.move!;
        final from = m.kind == 'stockpile' ? _player(a.player).stockpile : m.from;
        if (from < 0 || from == m.to) return Highlight(selected: [m.to], tint: color);
        final via = m.via;
        return Highlight(selected: [m.to], tint: color, marked: [?via], arrows: via == null ? [(from, m.to, color)] : [(from, via, color), (via, m.to, color)]);
      case 'fireCatapult':
        final from = catapultTargets(s, a.player)[a.target];
        return Highlight(target: a.target, arc: from == null ? null : (from, a.target!));
      case 'plan':
        final f = a.force;
        if (f != null) {
          final (marked, arrows) = _forcePath(f, to: a.target!, color: color);
          return Highlight(target: a.target, marked: marked, arrows: arrows);
        }
        final from = attackSource(s, a.player, a.target!, null);
        return Highlight(target: a.target, arrows: [if (from >= 0) (from, a.target!, color)]);
    }
    return null;
  }

  /// Lands that changed hands since `seat` last played, for the map behind
  /// the hand-off card.
  List<(int, Color)> _changedSince(int seat) {
    final since = _seenBy[seat] ?? _openedAt;
    final out = <int, Color>{};
    for (final le in s.log) {
      if (le.n <= since) continue;
      final e = le.event;
      if (e.kind == 'battle' && e.b('won')) out[e.i('target')] = _color(e.i('attacker'));
    }
    return [for (final MapEntry(:key, :value) in out.entries) (key, value)];
  }

  _Panel _renderWaiting({int? recapFor}) {
    final cur = currentPlayer(s);
    String title;
    var sub = InputMode.keyboard.value ? 'Use the arrows to look around the map. Back opens the menu.' : 'Tap a land to inspect it. Pinch to zoom in or out.';
    switch (s.phase) {
      case 'over':
        title = s.winner >= 0 ? '${_lordName(s.winner)} rules the land!' : 'Game over';
      case 'trade':
        final still = s.players.where((p) => p.alive && !s.trade.ready.contains(p.id)).map((p) => p.name).toList();
        title = 'Trading';
        sub = 'Still trading: ${still.join(', ')}.\n$sub';
      case 'production':
        title = 'Production';
      default:
        final plan = s.conquest.plan;
        if (s.phase == 'conquest' && plan != null && cur >= 0) {
          title = '${_lordName(cur)} attacks ${_tname(plan.target)}';
        } else {
          title = cur >= 0 ? '${_lordName(cur)} is ${_player(cur).ai ? 'thinking' : 'playing'}…' : phaseNames[s.phase]!;
        }
    }
    final plan = s.conquest.plan;
    final hl = recapFor != null
        ? Highlight(changed: _changedSince(recapFor))
        : _considered() ??
              (s.phase == 'conquest' && plan != null
                  ? Highlight(
                      target: plan.target,
                      arrows: [if (attackSource(s, cur, plan.target, plan.force) case final from when from >= 0) (from, plan.target, _color(cur))],
                    )
                  : const Highlight());
    return _Panel(
      [
        _who(s.phase == 'over' ? s.winner : cur, title, sub),
        if (s.phase == 'over') ...[
          TvButton('Play again (new map)', primary: true, focusNode: _first, onPressed: widget.onRematch),
          _gap(),
          TvButton('Back to the title', onPressed: widget.onExit),
        ],
      ],
      hl: hl,
      focus: s.phase == 'over' ? _Focus.first : _Focus.map,
      choosing: s.phase != 'over',
    );
  }

  _Panel _renderSelect(int seat) {
    final free = {
      for (var i = 0; i < s.territories.length; i++)
        if (s.territories[i].owner == -1) i,
    };
    return _pickPanel(
      seat,
      title: '${_player(seat).name}, claim a land',
      hint: 'Resource sites and lands next to your own are good picks.',
      lands: free,
      confirm: (t) => t < 0 ? 'Claim' : 'Claim ${_tname(t)}',
      onChoose: (t) => _act(Action('pick', seat, territory: t)),
    );
  }

  _Panel _renderPlace(int seat) {
    final mine = territoriesOf(s, seat).toSet();
    final lost = s.phase != 'production' || s.year > 1;
    var shown = <int>[];
    return _pickPanel(
      seat,
      title: '${_player(seat).name}, place your stockpile',
      hint: lost
          ? 'Yours was captured. It holds all your goods, so pick a land that is hard to take. The numbers are defense.'
          : 'It holds all your gold, iron, coal and timber; whoever conquers its land takes everything. The numbers are defense.',
      lands: mine,
      confirm: (t) => t < 0 ? 'Place stockpile' : 'Place it in ${_tname(t)}',
      onChoose: (t) {
        if (lost) _placedOn = '${s.year}:$seat';
        _act(Action('placeStockpile', seat, territory: t));
      },
      // Like moving it: OK on the map chooses, the panel places.
      confirmFirst: (_) => true,
      preview: (t) {
        final (view, lit) = _defenseWalk(t);
        shown = lit;
        return [view];
      },
      hl: (t) => Highlight(selectable: mine, selected: [?t], marked: shown, labels: _defenseLabels(mine)),
    );
  }

  /// Name bodies of water by where they lie: "North water", "East water".
  List<String> _waterNames(int t, List<int> seas) {
    final info = analyze(s.map);
    final (ax, ay) = cellXY(s.map, info.territories[t].anchor);
    const dirs = ['East', 'North-east', 'North', 'North-west', 'West', 'South-west', 'South', 'South-east'];
    final names = [
      for (final sea in seas)
        () {
          var dx = 0, dy = 0;
          for (final c in info.territories[t].coast[sea]!) {
            final (x, y) = cellXY(s.map, c);
            dx += x - ax;
            dy += y - ay;
          }
          final sector = (math.atan2(-dy.toDouble(), dx.toDouble()) / (math.pi / 4)).round();
          return dirs[(sector + 8) % 8];
        }(),
    ];
    return [
      for (var i = 0; i < names.length; i++)
        names.indexOf(names[i]) != names.lastIndexOf(names[i])
            ? '${names[i]} water ${names.sublist(0, i + 1).where((x) => x == names[i]).length}'
            : '${names[i]} water',
    ];
  }

  _Panel _renderDevelop(int seat) {
    final p = _player(seat);
    final level = s.settings.level;
    final mine = territoriesOf(s, seat);
    final catalog = ['city', 'weapon', if (level >= 3) 'boat', if (s.settings.domination) 'catapult'];
    String name(String it) => it == 'catapult' ? 'Catapult' : _itemLabel[it]!;
    String price(String it, {bool payableOnly = false}) {
      if (it == 'catapult') return '$catapultCost goods · $shotCost per shot';
      return recipes(level, it).where((r) => !payableOnly || canPay(p.stock, r.cost)).map((r) => costText(r.cost)).join(' or ');
    }

    final can = affordable(s, seat);
    if (p.stock.total >= catapultCost && mine.any((t) => canPlace(s, seat, 'catapult', t))) can.add('catapult');
    final item = _buildItem;
    final preferred = can.contains(_returnToItem) ? _returnToItem : can.firstOrNull;
    final choices = item == null ? can : [item];
    final places = {
      for (final t in mine)
        if (choices.any((it) => canPlace(s, seat, it, t))) t,
    };
    void back() => setState(() => _buildBack());
    void chooseLand(int t) {
      if (!places.contains(t)) return;
      setState(() {
        _cursor = t;
        _buildAt = t;
        _preview = null;
      });
    }

    // Preview only the affected lands. Moving the cursor doesn't need a
    // copy of the entire game or a new production calculation for every lord.
    ({String effect, List<int> marked}) impact(String it, int t) {
      if (it == 'city') {
        final sites = [
          for (final n in [t, ...neighbors(s, t)])
            if (s.territories[n].owner == seat && s.territories[n].site != null && s.territories[n].site != 'horses' && !isDoubled(s, n)) n,
        ];
        final gain = sites.isEmpty ? 'No extra goods' : '+${sites.length} ${sites.length == 1 ? 'good' : 'goods'} a year';
        return (effect: '$gain · defense +2', marked: sites);
      }
      if (it == 'catapult') {
        final targets = targetsFrom(s, seat, t);
        return (effect: '${targets.length} ${targets.length == 1 ? 'target' : 'targets'} in range', marked: targets);
      }
      if (it == 'weapon') {
        final before = defense(s, t);
        return (effect: 'Defense $before to ${before + 3}', marked: const <int>[]);
      }
      return (effect: 'Carries forces over water', marked: const <int>[]);
    }

    // One purchase per payment method and, for boats, per open coastline.
    List<_Purchase> options(int t) {
      final info = analyze(s.map);
      final out = <_Purchase>[];
      for (final it in choices) {
        if (!canPlace(s, seat, it, t)) continue;
        final (:effect, :marked) = impact(it, t);
        if (it == 'catapult') {
          out.add((
            key: 'catapult',
            label: 'Build catapult',
            icon: it,
            sub: '${costText(catapultPayment(p.stock, catapultCost))} · $effect',
            action: Action('buildCatapult', seat, territory: t),
            marked: marked,
            sea: null,
          ));
          continue;
        }
        final payable = recipes(level, it).where((r) => canPay(p.stock, r.cost));
        if (it == 'boat') {
          final seas = info.territories[t].seas.where((x) => freeBerths(s, t, x) > 0).toList();
          final names = _waterNames(t, seas);
          for (var k = 0; k < seas.length; k++) {
            for (final r in payable) {
              out.add((
                key: 'boat:${seas[k]}:${r.pay}',
                label: seas.length > 1 ? 'Boat on ${names[k]}' : 'Build boat',
                sub: '${costText(r.cost)} · $effect',
                icon: 'boat',
                action: Action('build', seat, item: 'boat', territory: t, pay: r.pay, sea: seas[k]),
                marked: const [],
                sea: seas[k],
              ));
            }
          }
        } else {
          for (final r in payable) {
            out.add((
              key: '$it:${r.pay}',
              label: 'Build $it',
              sub: '${costText(r.cost)} · $effect',
              icon: it,
              action: Action('build', seat, item: it, territory: t, pay: r.pay),
              marked: marked,
              sea: null,
            ));
          }
        }
      }
      return out;
    }

    // Confirm the cost and, for a boat, which water to launch on.
    final at = _buildAt;
    if (at != null && places.contains(at)) {
      final actions = options(at);
      final info = analyze(s.map);
      if (!actions.any((a) => a.key == _preview)) _preview = actions.firstOrNull?.key;
      final chooseSea = actions.map((a) => a.sea).whereType<int>().toSet().length > 1;
      final compare = chooseSea || (item == null && !InputMode.touch.value && actions.length > 1);
      String buttonLabel(_Purchase option) {
        if (item == null || chooseSea || actions.length == 1) return option.label;
        if (option.action.pay == 'gold') return 'Pay with gold';
        return item == 'boat' ? 'Pay with timber' : 'Pay with goods';
      }

      final shown = actions.where((a) => a.key == _preview).firstOrNull;
      final ghosts = <(int, bool)>[];
      if (shown?.sea != null) {
        for (final sea in info.territories[at].seas.where((x) => freeBerths(s, at, x) > 0)) {
          ghosts.add((info.territories[at].coast[sea]![s.territories[at].boats.where((b) => b == sea).length], sea == shown!.sea));
        }
      }
      return _Panel(
        [
          _who(seat, item == null ? 'Build in ${_tname(at)}' : 'Build a $item', null),
          _stockLine(seat),
          _landCard(at, seat),
          for (var i = 0; i < actions.length; i++) ...[
            TvButton(
              buttonLabel(actions[i]),
              icon: actions[i].icon,
              sub: actions[i].sub,
              focusNode: i == 0 ? _primary : null,
              selected: compare && actions[i].key == _preview,
              onPreview: compare
                  ? () {
                      if (_preview != actions[i].key) setState(() => _preview = actions[i].key);
                    }
                  : null,
              onPressed: () {
                _act(actions[i].action);
                setState(() {
                  _buildAt = null;
                  _buildItem = null;
                  _returnToItem = null;
                  _preview = null;
                });
              },
            ),
            _gap(6),
          ],
          TvButton(item == null ? 'Back to choices' : 'Choose another land', onPressed: back),
        ],
        hl: Highlight(selectable: places, selected: [at], marked: shown?.marked ?? const [], ghosts: ghosts),
        focus: _Focus.primary,
        pickOnTap: true,
        onPick: chooseLand,
        onPoint: (t) {
          if (t < 0) back();
          return false;
        },
      );
    }

    if (item != null) {
      final keys = InputMode.keyboard.value;
      final valid = places.contains(_cursor);
      final preview = valid ? impact(item, _cursor) : null;
      return _Panel(
        [
          _who(seat, 'Place a $item', keys ? 'Choose a lit land with OK. Back changes the item.' : 'Choose a lit land to review the cost.'),
          _stockLine(seat),
          _p(price(item, payableOnly: true), tSmall),
          if (_cursor >= 0) _landCard(_cursor, seat),
          if (preview != null) _p(preview.effect) else if (_cursor >= 0) _p('You can’t build a $item here.'),
          if (!keys) TvButton('Change item', onPressed: back),
        ],
        hl: Highlight(selectable: places, selected: [if (valid) _cursor], marked: preview?.marked ?? const []),
        focus: _Focus.map,
        choosing: true,
        pickOnTap: true,
        onPick: chooseLand,
        onPoint: (t) {
          if (t < 0 && !keys) back();
          return false;
        },
      );
    }

    return _Panel(
      [
        _who(seat, can.isEmpty ? '${p.name}, development' : '${p.name}, what will you build?', null),
        _stockLine(seat),
        for (final it in can) ...[
          TvButton(
            name(it),
            icon: it,
            sub: price(it, payableOnly: true),
            focusNode: it == preferred ? _primary : null,
            onPressed: () => setState(() => _buildItem = it),
          ),
          _gap(6),
        ],
        if (can.isEmpty)
          _p(p.stockpile < 0 ? 'Your stockpile was captured. Production comes next.' : 'Nothing to build this turn. Save your goods for next year.'),
        TvButton('Done building', primary: can.isEmpty, focusNode: can.isEmpty ? _primary : null, onPressed: () => _act(Action('done', seat))),
        if (can.length < catalog.length) ...[
          _heading('Unavailable'),
          for (final it in catalog)
            if (!can.contains(it)) _p('${name(it)} · ${mine.any((t) => canPlace(s, seat, it, t)) ? price(it) : 'No suitable land'}', tSmall),
        ],
      ],
      hl: Highlight(selectable: places),
      focus: _Focus.primary,
      pickOnTap: true,
      onPick: chooseLand,
    );
  }

  // Trading -------------------------------------------------------------------

  _Panel _renderTrade(int seat) {
    final me = _player(seat);
    final others = s.players.where((p) => p.alive && p.id != seat).toList();
    if (!others.any((o) => o.id == _tradeTo)) _tradeTo = others.isEmpty ? -1 : others.first.id;
    final incoming = s.trade.offers.where((o) => o.to == seat).toList();
    final outgoing = s.trade.offers.where((o) => o.from == seat).toList();
    final children = <Widget>[
      _who(
        seat,
        '${me.name}: trading',
        others.any((o) => o.ai) ? 'Computer lords accept a deal if it helps them.' : 'Make deals out loud, then record them here.',
      ),
      _stockLine(seat),
    ];
    var firstUsed = false;
    FocusNode? first() {
      if (firstUsed) return null;
      firstUsed = true;
      return _first;
    }

    String preview(Stock receive, Stock pay) {
      final after = me.stock.copy();
      for (final g in goods) {
        after[g] += receive[g] - pay[g];
      }
      final unlocked = <String>[];
      for (final item in _itemLabel.keys) {
        final costs = recipes(s.settings.level, item);
        if (costs.any((r) => canPay(me.stock, r.cost)) || !costs.any((r) => canPay(after, r.cost))) continue;
        if (territoriesOf(s, seat).any((t) => canPlace(s, seat, item, t))) unlocked.add(_itemLabel[item]!.toLowerCase());
      }
      return unlocked.isEmpty ? 'After this you would have ${stockText(after)}.' : 'After this you could build a ${unlocked.join(' or a ')}.';
    }

    for (final o in incoming) {
      final available = canPay(me.stock, o.get) && canPay(_player(o.from).stock, o.give);
      children.addAll([
        _offerCard(o.from, [
          TextSpan(
            text: _lordName(o.from),
            style: const TextStyle(fontWeight: FontWeight.w800, color: textColor),
          ),
          TextSpan(text: ' gives ${stockText(o.give)} for ${stockText(o.get)}.\n'),
          TextSpan(text: available ? preview(o.give, o.get) : 'The goods are no longer available.', style: tSmall),
        ]),
        Row(
          children: [
            Expanded(
              child: TvButton(
                'Accept',
                primary: true,
                focusNode: first(),
                onPressed: available ? () => _act(Action('respond', seat, offer: o.id, accept: true)) : null,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TvButton('Decline', onPressed: () => _act(Action('respond', seat, offer: o.id, accept: false))),
            ),
          ],
        ),
        _gap(12),
      ]);
    }
    for (final o in outgoing) {
      children.addAll([
        _offerCard(o.to, [
          const TextSpan(text: 'To '),
          TextSpan(
            text: _lordName(o.to),
            style: const TextStyle(fontWeight: FontWeight.w800, color: textColor),
          ),
          TextSpan(text: ': ${stockText(o.give)} for ${stockText(o.get)} (waiting)'),
        ]),
        TvButton('Withdraw', onPressed: () => _act(Action('withdraw', seat, offer: o.id))),
        _gap(12),
      ]);
    }
    if (_tradeTo >= 0) {
      final partner = _player(_tradeTo);
      final partnerLocal = _local(_tradeTo);
      for (final g in goods) {
        _give[g] = math.min(_give[g], me.stock[g]);
        _get[g] = math.min(_get[g], partner.stock[g]);
      }
      final empty = _give.isEmpty && _get.isEmpty;
      Widget stepper(Stock stock, String g, int max) => TvSpinner<int>(
        label: goodLabels[g]!,
        dot: goodColors[g],
        values: [for (var i = 0; i <= max; i++) i],
        value: stock[g],
        wrap: false,
        show: (v) => '$v of $max',
        onChanged: (v) => setState(() => stock[g] = v),
      );
      // Suggested swaps: the goods you lack for something, against goods you
      // have to spare that the partner could use.
      final suggestions = <(String, Stock, Stock, String)>[];
      for (final it in const ['city', 'weapon', 'boat']) {
        for (final r in recipes(s.settings.level, it)) {
          if (canPay(me.stock, r.cost) || suggestions.length >= 2) continue;
          final want = Stock(), give = Stock();
          var ok = true;
          for (final g in goods) {
            final miss = r.cost[g] - me.stock[g];
            if (miss <= 0) continue;
            if (partner.stock[g] < miss) ok = false;
            want[g] = miss;
          }
          if (!ok || want.isEmpty) continue;
          var need = want.total;
          for (final g in goods) {
            final spare = me.stock[g] - r.cost[g];
            if (spare <= 0 || need <= 0) continue;
            final n = math.min(spare, need);
            give[g] = n;
            need -= n;
          }
          if (need > 0) continue;
          final label = 'Give ${costText(give)}, get ${costText(want)}';
          if (!suggestions.any((x) => x.$1 == label)) suggestions.add((label, give, want, it));
        }
      }
      children.addAll([
        _heading('New offer'),
        TvSpinner<int>(
          focusNode: first(),
          label: 'Trade with',
          values: [for (final o in others) o.id],
          value: _tradeTo,
          dot: _color(_tradeTo),
          show: (id) => _lordName(id),
          onChanged: (id) => setState(() => _tradeTo = id),
        ),
        _gap(6),
        for (final (label, give, get, it) in suggestions) ...[
          TvButton(
            label,
            icon: 'trade',
            sub: 'Then you could build a ${_itemLabel[it]!.toLowerCase()}',
            onPressed: () => setState(() {
              _give = give.copy();
              _get = get.copy();
            }),
          ),
          _gap(6),
        ],
        _heading('${me.name} gives'),
        for (final g in goods)
          if (me.stock[g] > 0) ...[stepper(_give, g, me.stock[g]), _gap(6)],
        _heading('${partner.name} gives'),
        for (final g in goods)
          if (partner.stock[g] > 0) ...[stepper(_get, g, partner.stock[g]), _gap(6)],
        if (!empty) _p(preview(_get, _give), tSmall),
        _gap(4),
        TvButton(
          partnerLocal ? 'Make this trade' : 'Offer to ${partner.name}',
          icon: 'trade',
          primary: !empty,
          focusNode: _primary,
          onPressed: empty ? null : () => _makeOffer(seat, _tradeTo, partnerLocal),
        ),
        _gap(),
      ]);
    }
    children.add(TvButton('Done trading', primary: _give.isEmpty && _get.isEmpty, onPressed: () => _act(Action('ready', seat, ready: true))));
    final still = s.players.where((p) => p.alive && !s.trade.ready.contains(p.id)).map((p) => p.name).toList();
    children.addAll([_gap(), _p('Still trading: ${still.join(', ')}', tSmall)]);
    return _Panel(children, focus: _Focus.first, onPick: (_) => _first.requestFocus());
  }

  Widget _offerCard(int who, List<InlineSpan> spans) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: chip.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
    child: Row(
      children: [
        Dot(_color(who)),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(TextSpan(children: spans), style: tBody),
        ),
      ],
    ),
  );

  void _makeOffer(int seat, int to, bool local) {
    final id = s.trade.nextId;
    final err = widget.session.dispatch(Action('offer', seat, to: [to], give: _give.copy(), get: _get.copy()));
    if (err != null) return _toast(err, error: true);
    if (local) {
      // Both people are in front of this TV and agreed out loud.
      final e2 = widget.session.dispatch(Action('respond', to, offer: id, accept: true));
      if (e2 != null) _toast(e2, error: true);
    } else {
      _toast('Offer sent to ${_lordName(to)}');
    }
    setState(() {
      _give = Stock();
      _get = Stock();
    });
  }

  // Shipment ------------------------------------------------------------------

  List<({int to, int? via})> _horseDests(int seat, int from) {
    final T = s.territories;
    final out = <({int to, int? via})>[];
    final seen = <int>{};
    for (final n in neighbors(s, from)) {
      if (T[n].owner == seat && !T[n].horse && seen.add(n)) out.add((to: n, via: null));
    }
    for (final via in neighbors(s, from)) {
      if (T[via].owner != seat) continue;
      for (final n in neighbors(s, via)) {
        if (n == from || seen.contains(n) || T[n].owner != seat || T[n].horse) continue;
        out.add((to: n, via: via));
        seen.add(n);
      }
    }
    return out;
  }

  List<({int to, int sea})> _boatDests(int seat, int from) {
    final info = analyze(s.map);
    return [
      for (final sea in s.territories[from].boats.toSet())
        for (final t in info.seas[sea].coast)
          if ((s.settings.level >= 4 || (s.territories[from].catapult && !s.territories[t].catapult)) &&
              t != from &&
              s.territories[t].owner == seat &&
              freeBerths(s, t, sea) > 0)
            (to: t, sea: sea),
    ];
  }

  List<int> _shipSources(int seat, String kind) {
    final T = s.territories;
    final mine = territoriesOf(s, seat);
    return switch (kind) {
      'catapult' => mine.where((t) => T[t].catapult && neighbors(s, t).any((n) => T[n].owner == seat && !T[n].catapult)).toList(),
      'weapon' => mine.where((t) => T[t].weapon && neighbors(s, t).any((n) => T[n].owner == seat && !T[n].weapon)).toList(),
      'horse' => mine.where((t) => T[t].horse && _horseDests(seat, t).isNotEmpty).toList(),
      'boat' => mine.where((t) => T[t].boats.isNotEmpty && _boatDests(seat, t).isNotEmpty).toList(),
      _ => <int>[],
    };
  }

  /// The move a shipped piece makes, with what it carries.
  Move _pieceMove(int seat, String kind, int from, int to) {
    final T = s.territories;
    if (kind == 'weapon' || kind == 'catapult') return Move(kind, from: from, to: to);
    if (kind == 'horse') {
      final d = _horseDests(seat, from).firstWhere((x) => x.to == to);
      final weaponAt = T[from].weapon ? from : (d.via != null && T[d.via!].weapon ? d.via : null);
      return Move('horse', from: from, to: to, via: d.via, weaponFrom: _carryWeapon && weaponAt != null && !T[to].weapon ? weaponAt : null);
    }
    final d = _boatDests(seat, from).firstWhere((x) => x.to == to);
    return Move(
      'boat',
      from: from,
      to: to,
      sea: d.sea,
      catapult: (_carryCatapult || s.settings.level == 3) && T[from].catapult && !T[to].catapult,
      horse: _carryHorse && T[from].horse && !T[to].horse,
      weapon: _carryWeapon && T[from].weapon && !T[to].weapon,
    );
  }

  /// What a piece could take along on this move: 'weapon', 'horse'.
  List<String> _carryable(int seat, String kind, int from, int to) {
    final T = s.territories;
    if (kind == 'horse') {
      final d = _horseDests(seat, from).firstWhere((x) => x.to == to);
      final weaponAt = T[from].weapon || (d.via != null && T[d.via!].weapon);
      return [if (weaponAt && !T[to].weapon) 'weapon'];
    }
    if (kind == 'boat' && s.settings.level >= 4) {
      return [if (T[from].horse && !T[to].horse) 'horse', if (T[from].weapon && !T[to].weapon) 'weapon', if (T[from].catapult && !T[to].catapult) 'catapult'];
    }
    return const [];
  }

  /// A move's route on the map: the lands it passes (marked) and its arrows.
  (List<int>, List<(int, int, Color)>) _moveRoute(Move m, int from, Color color) {
    if (m.via != null) return ([m.via!], [(from, m.via!, color), (m.via!, m.to, color)]);
    return (const [], [(from, m.to, color)]);
  }

  _Panel _renderShip(int seat) {
    final T = s.territories;
    final p = _player(seat);
    final color = _color(seat);
    final mine = territoriesOf(s, seat).toSet();
    final stock = p.stockpile;
    void skip() => _act(Action('done', seat));
    void back() => setState(() => _shipBack());
    void toMenu() => setState(() {
      _shipKind = null;
      _shipFrom = null;
      _shipTo = null;
    });
    final kind = _shipKind, from = _shipFrom, to = _shipTo;
    final justPlaced = _placedOn == '${s.year}:$seat';

    // The menu: what to move.
    if (kind == null) {
      final verbs = <(String, String, String)>[
        if (stock >= 0 && mine.length > 1 && !justPlaced) ('stockpile', 'Move stockpile', 'It is in ${_tname(stock)}, defense ${defense(s, stock)}'),
        if (s.settings.domination && _shipSources(seat, 'catapult').isNotEmpty) ('catapult', 'Move a catapult', 'To a neighboring land'),
        if (s.settings.level == 3 && s.settings.domination && _shipSources(seat, 'boat').isNotEmpty) ('boat', 'Ship a catapult', 'Sail to a friendly coast'),
        if (s.settings.level >= 4) ...[
          if (_shipSources(seat, 'horse').isNotEmpty) ('horse', 'Move a horse', 'One or two lands, maybe with a weapon'),
          if (_shipSources(seat, 'weapon').isNotEmpty) ('weapon', 'Move a weapon', 'To a land next to it'),
          if (_shipSources(seat, 'boat').isNotEmpty)
            ('boat', 'Sail a boat', s.settings.domination ? 'Carry a catapult or lighter cargo' : 'Carrying a horse or weapon'),
        ],
      ];
      return _Panel(
        [
          _who(seat, '${p.name}: shipment', verbs.isEmpty ? 'Nothing to move this year.' : 'One move, or none.'),
          if (justPlaced && stock >= 0) _p('Your stockpile is now in ${_tname(stock)}, defense ${defense(s, stock)}.'),
          for (var i = 0; i < verbs.length; i++) ...[
            TvButton(
              verbs[i].$2,
              icon: verbs[i].$1,
              sub: verbs[i].$3,
              focusNode: i == 0 ? _primary : null,
              onPressed: () => setState(() => _shipKind = verbs[i].$1),
            ),
            _gap(),
          ],
          TvButton('End shipment', primary: verbs.isEmpty, focusNode: verbs.isEmpty ? _primary : null, onPressed: skip),
        ],
        hl: Highlight(marked: [if (stock >= 0) stock]),
        focus: _Focus.primary,
      );
    }

    if (kind == 'stockpile') {
      // Its own land is lit too: choosing it is another way not to move it.
      final opts = mine.toSet();
      var shown = <int>[];
      return _pickPanel(
        seat,
        title: 'Move your stockpile',
        hint: 'The numbers are defense; it is now in ${_tname(stock)} (${defense(s, stock)}). Choose it to leave it there.',
        lands: opts,
        confirm: (t) => t < 0 ? 'Move stockpile' : (t == stock ? 'Leave it in ${_tname(t)}' : 'Move it to ${_tname(t)}'),
        onChoose: (t) => t == stock ? toMenu() : _act(Action('ship', seat, move: Move('stockpile', to: t))),
        onBack: back,
        start: stock,
        confirmFirst: (t) => t != stock,
        cancelLabel: "Don't move it",
        onCancel: toMenu,
        preview: (t) {
          final (view, lit) = _defenseWalk(t);
          shown = lit;
          return [view];
        },
        hl: (t) => Highlight(
          selectable: opts,
          selected: [?t],
          marked: [...shown, stock],
          labels: _defenseLabels(mine),
          arrows: [if (t != null && t != stock) (stock, t, color)],
        ),
      );
    }

    final noun = kind == 'boat' ? 'boat' : kind;
    // Which one?
    if (from == null) {
      final sources = _shipSources(seat, kind).toSet();
      return _pickPanel(
        seat,
        title: 'Which $noun?',
        lands: sources,
        confirm: (t) => t < 0 ? 'This $noun' : 'The $noun in ${_tname(t)}',
        onChoose: (t) => setState(() {
          _shipFrom = t;
          _carryHorse = false;
          _carryWeapon = false;
          _carryCatapult = false;
        }),
        onBack: back,
      );
    }

    final dests = switch (kind) {
      'catapult' => neighbors(s, from).where((n) => T[n].owner == seat && !T[n].catapult).toSet(),
      'weapon' => neighbors(s, from).where((n) => T[n].owner == seat && !T[n].weapon).toSet(),
      'horse' => _horseDests(seat, from).map((d) => d.to).toSet(),
      _ => _boatDests(seat, from).map((d) => d.to).toSet(),
    };
    // Where to?
    if (to == null) {
      return _pickPanel(
        seat,
        title: 'Move the $noun to…',
        hint: kind == 'boat' && s.settings.level == 3 ? 'Carrying the catapult from ${_tname(from)}.' : 'From ${_tname(from)}.',
        preview: kind == 'catapult' || (kind == 'boat' && T[from].catapult)
            ? (t) => [_p('Catapult · ${targetsFrom(s, seat, t).length} targets in range')]
            : null,
        lands: dests,
        confirm: (t) => t < 0 ? 'Move it' : 'Move it to ${_tname(t)}',
        onChoose: (t) {
          // With something it could take along, ask; otherwise move.
          if (_carryable(seat, kind, from, t).isEmpty) {
            _act(Action('ship', seat, move: _pieceMove(seat, kind, from, t)));
          } else {
            setState(() => _shipTo = t);
          }
        },
        onBack: back,
        start: from,
        // With nothing to take along there is no next step, so ask first.
        confirmFirst: (t) => _carryable(seat, kind, from, t).isEmpty,
        cancelLabel: "Don't move it",
        onCancel: toMenu,
        hl: (t) {
          final (marked, arrows) = t == null ? (const <int>[], const <(int, int, Color)>[]) : _moveRoute(_pieceMove(seat, kind, from, t), from, color);
          return Highlight(selectable: dests, selected: [from, ?t], marked: marked, arrows: arrows);
        },
      );
    }

    // What it takes along, then go.
    final carry = _carryable(seat, kind, from, to);
    final m = _pieceMove(seat, kind, from, to);
    final (marked, arrows) = _moveRoute(m, from, color);
    return _Panel(
      [
        _who(seat, 'Move the $noun to ${_tname(to)}', 'Take anything along?'),
        if (carry.contains('horse')) ...[
          TvButton(
            'Carry the horse',
            icon: 'horse',
            selected: _carryHorse,
            focusNode: _first,
            onPressed: () => setState(() {
              _carryCatapult = false;
              _carryHorse = !_carryHorse;
            }),
          ),
          _gap(6),
        ],
        if (carry.contains('weapon')) ...[
          TvButton(
            kind == 'horse' ? 'Pick up the weapon' : 'Carry the weapon',
            icon: 'weapon',
            selected: _carryWeapon,
            focusNode: carry.contains('horse') ? null : _first,
            onPressed: () => setState(() {
              _carryCatapult = false;
              _carryWeapon = !_carryWeapon;
            }),
          ),
          _gap(6),
        ],
        if (carry.contains('catapult')) ...[
          TvButton(
            'Carry the catapult',
            icon: 'catapult',
            sub: 'Takes all cargo space',
            selected: _carryCatapult,
            focusNode: carry.first == 'catapult' ? _first : null,
            onPressed: () => setState(() {
              _carryHorse = false;
              _carryWeapon = false;
              _carryCatapult = !_carryCatapult;
            }),
          ),
          _gap(6),
        ],
        _gap(4),
        TvButton(
          'Move',
          primary: true,
          focusNode: _primary,
          onPressed: () => _act(Action('ship', seat, move: m)),
        ),
        _gap(),
        TvButton('Back', onPressed: back),
      ],
      hl: Highlight(selected: [from, to], marked: marked, arrows: arrows),
      focus: _Focus.primary,
    );
  }

  // Conquest ------------------------------------------------------------------

  Set<int> _attackTargets(int seat) {
    final out = <int>{};
    for (var id = 0; id < s.territories.length; id++) {
      if (s.territories[id].owner == seat) continue;
      if (neighbors(s, id).any((n) => s.territories[n].owner == seat)) out.add(id);
    }
    if (s.settings.level >= 3) {
      final info = analyze(s.map);
      for (final t in s.territories) {
        if (t.owner != seat) continue;
        for (final sea in t.boats.toSet()) {
          for (final id in info.seas[sea].coast) {
            if (s.territories[id].owner != seat && freeBerths(s, id, sea) > 0) out.add(id);
          }
        }
      }
    }
    return out;
  }

  /// Every reinforcement the rules allow. Units in lands bordering the target
  /// already count, so bringing them adds no strength, but they move in if you
  /// win (and are lost if you lose).
  List<_ForceOption> _forceOptions(int seat, int target) {
    final T = s.territories;
    bool mine(int t) => T[t].owner == seat;
    final out = <_ForceOption>[if (neighbors(s, target).any(mine)) _ForceOption(null, 'Just my borders', 0)];
    void add(Force f, String label) => out.add(_ForceOption(f, label, forceBonus(s, target, f)));
    final seenHorse = <int>{};
    for (final via in neighbors(s, target)) {
      if (!mine(via)) continue;
      for (final from in neighbors(s, via)) {
        if (from == target || seenHorse.contains(from) || !mine(from) || !T[from].horse || adjacent(s, from, target)) continue;
        seenHorse.add(from);
        add(Force('horse', from, via: via), 'Horse from ${_tname(from)}');
        if (T[from].weapon) add(Force('horse', from, via: via, weaponFrom: from), 'Horse + weapon from ${_tname(from)}');
        if (T[via].weapon) add(Force('horse', from, via: via, weaponFrom: via), 'Horse from ${_tname(from)} + weapon from ${_tname(via)}');
      }
    }
    for (final from in neighbors(s, target)) {
      if (!mine(from)) continue;
      if (T[from].horse) {
        add(Force('horse', from), 'Horse from ${_tname(from)}');
        if (T[from].weapon) add(Force('horse', from, weaponFrom: from), 'Horse + weapon from ${_tname(from)}');
      }
      if (T[from].catapult && !T[target].catapult) add(Force('catapult', from), 'Catapult from ${_tname(from)}');
      if (T[from].weapon) add(Force('weapon', from), 'Weapon from ${_tname(from)}');
    }
    if (s.settings.level >= 3) {
      final seas = analyze(s.map).territories[target].seas;
      for (var from = 0; from < T.length; from++) {
        final t = T[from];
        if (t.owner != seat) continue;
        for (final sea in t.boats.toSet()) {
          if (!seas.contains(sea) || freeBerths(s, target, sea) <= 0) continue;
          final at = _tname(from);
          add(Force('boat', from, sea: sea), 'Boat from $at');
          if (t.catapult && !T[target].catapult) add(Force('boat', from, sea: sea, catapult: true), 'Boat + catapult from $at');
          if (t.horse) add(Force('boat', from, sea: sea, horse: true), 'Boat + horse from $at');
          if (t.weapon) add(Force('boat', from, sea: sea, weapon: true), 'Boat + weapon from $at');
          if (t.horse && t.weapon) add(Force('boat', from, sea: sea, horse: true, weapon: true), 'Boat + horse + weapon from $at');
        }
      }
    }
    return out;
  }

  List<String> _units(Force? f) => f == null
      ? []
      : f.kind == 'weapon' || f.kind == 'catapult'
      ? [f.kind]
      : f.kind == 'horse'
      ? ['horse', if (f.weaponFrom != null) 'weapon']
      : ['boat', if (f.catapult) 'catapult', if (f.horse) 'horse', if (f.weapon) 'weapon'];

  String _list(List<String> xs) => xs.length <= 1 ? xs.join() : '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}';

  Widget _vsView(int att, int def, {String? failure, String attackLabel = 'Attack'}) {
    final odds = oddsFor(s.settings.chance, att, def);
    final verdict =
        failure ??
        (odds >= 1
            ? 'Wins'
            : odds <= 0
            ? 'Fails'
            : '${(odds * 100).round()}%');
    Widget side(String label, int v, Color c) => Column(
      children: [
        Text(label, style: tSmall),
        Text(
          '$v',
          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: c, height: 1.1),
        ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(color: chip.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          side(attackLabel, att, ok),
          Expanded(
            child: Text(
              verdict,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: failure != null || odds <= 0 ? danger : (odds >= 1 ? ok : accent)),
            ),
          ),
          side('Defense', def, danger),
        ],
      ),
    );
  }

  Widget _outcomeView(int target, Force? force, double odds) {
    final t = s.territories[target];
    final yours = _units(force);
    final moving = yours
        .where(
          (u) =>
              u == 'boat' ||
              !(u == 'horse'
                  ? t.horse
                  : u == 'catapult'
                  ? t.catapult
                  : t.weapon),
        )
        .toList();
    final clash = yours
        .where(
          (u) =>
              u != 'boat' &&
              (u == 'horse'
                  ? t.horse
                  : u == 'catapult'
                  ? t.catapult
                  : t.weapon),
        )
        .toList();
    final stuff = <String>[
      if (t.site != null) goodLabels[t.site]!.toLowerCase(),
      if (t.city) 'a city',
      if (t.weapon) 'a weapon',
      if (t.catapult) 'a catapult',
      if (t.horse) 'a horse',
      if (t.boats.isNotEmpty) t.boats.length > 1 ? '${t.boats.length} boats' : 'a boat',
      if (t.owner >= 0 && _player(t.owner).stockpile == target) 'their stockpile (${stockText(_player(t.owner).stock)})',
    ];
    final lose = [
      yours.isEmpty ? 'you lose nothing' : 'you lose your ${_list(yours)}',
      if (s.conquest.attacksLeft > 1 && s.settings.chance != 'low') 'your attacks end this turn',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text: 'If you win: ',
              style: TextStyle(color: ok, fontWeight: FontWeight.w700),
            ),
            TextSpan(text: 'you take ${_tname(target)}${stuff.isEmpty ? '' : ' with ${_list(stuff)}'}.'),
            if (moving.isNotEmpty) TextSpan(text: ' Your ${_list(moving)} ${moving.length > 1 ? 'move' : 'moves'} in.'),
            if (clash.isNotEmpty) TextSpan(text: ' Only one ${_list(clash)} fits per land: you keep theirs.'),
            if (odds < 1) ...[
              const TextSpan(
                text: '\nIf you lose: ',
                style: TextStyle(color: danger, fontWeight: FontWeight.w700),
              ),
              TextSpan(text: '${_list(lose)}.'),
            ],
          ],
        ),
        style: tMuted,
      ),
    );
  }

  _Panel _renderConquest(int seat) {
    final p = _player(seat);
    final plan = s.conquest.plan;
    final left = s.conquest.attacksLeft;
    final color = _color(seat);

    if (plan != null) {
      // Attack planned; maybe waiting on neighbors.
      final pv = previewAttack(s, seat, plan.target, plan.force);
      var att = pv.attack, def = pv.defense;
      final lines = <Widget>[];
      FocusNode? firstAsk = _first;
      for (final a in plan.allies) {
        if (a.side == 'attacker') att += a.strength;
        if (a.side == 'defender') def += a.strength;
        final name = _lordName(a.player);
        if (a.side == null && _local(a.player)) {
          // A neighbor at this TV answers here: ask them out loud.
          final node = firstAsk;
          firstAsk = null;
          lines.addAll([
            _offerCard(a.player, [
              TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w800, color: textColor),
              ),
              TextSpan(text: ' (+${a.strength}), which side?'),
            ]),
            TvButton(
              'Help ${p.name}',
              focusNode: node,
              onPressed: () => _act(Action('ally', a.player, side: 'attacker')),
            ),
            _gap(6),
            TvButton('Help ${_lordName(plan.defender)}', onPressed: () => _act(Action('ally', a.player, side: 'defender'))),
            _gap(6),
            TvButton('Stay out', onPressed: () => _act(Action('ally', a.player, side: 'neutral'))),
            _gap(12),
          ]);
        } else {
          final what = a.side == null
              ? 'is deciding…'
              : a.side == 'neutral'
              ? 'stays out'
              : a.side == 'attacker'
              ? 'joins you (+${a.strength})'
              : 'defends (+${a.strength})';
          lines.add(
            _offerCard(a.player, [
              TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w800, color: textColor),
              ),
              TextSpan(text: ' $what'),
            ]),
          );
        }
      }
      final pending = plan.allies.any((a) => a.side == null);
      return _Panel(
        [
          _who(seat, '${p.name} attacks ${_tname(plan.target)}', pending ? 'Neighbors with forces nearby choose a side.' : 'Everyone has chosen.'),
          _vsView(att, def),
          ...lines,
          TvButton(
            'Attack!',
            icon: 'swords',
            primary: true,
            focusNode: firstAsk == null ? _primary : _first,
            onPressed: pending
                ? null
                : () {
                    _aim = null;
                    _mode = 'menu';
                    _act(Action('attack', seat));
                  },
          ),
          _gap(),
          TvButton(
            'Call it off',
            onPressed: () {
              _aim = null;
              _mode = 'aim';
              _act(Action('cancel', seat));
            },
          ),
        ],
        hl: Highlight(
          target: plan.target,
          marked: _forcePath(plan.force).$1,
          arrows: _forcePath(plan.force, to: plan.target, color: color).$2,
        ),
        focus: _Focus.first,
        onPick: (_) => _first.requestFocus(),
      );
    }

    final targets = _attackTargets(seat);
    final spent = left <= 0;
    if (_aim != null && (spent || !targets.contains(_aim))) _aim = null;
    if (spent && (_mode == 'aim' || _mode == 'stock')) _mode = 'menu';
    final title =
        '${p.name}: ${spent
            ? 'no attacks left'
            : left == 1
            ? 'one attack left'
            : '$left attacks'}';
    final mine = territoriesOf(s, seat).toSet();
    final canMoveStock = !spent && !s.conquest.usedStockpileMove && mine.length > 1 && _placedOn != '${s.year}:$seat';
    if (_mode == 'stock' && !canMoveStock) _mode = 'menu';
    // Each land you can attack shows its best odds.
    final labels = <int, String>{};
    int? best;
    var bestOdds = -1.0;
    if (!spent) {
      for (final t in targets) {
        var o = 0.0;
        for (final f in [null, ..._forceOptions(seat, t).map((x) => x.force)]) {
          final pv = previewAttack(s, seat, t, f);
          if (pv.possible) o = math.max(o, oddsFor(s.settings.chance, pv.attack, pv.defense));
        }
        labels[t] = '${(o * 100).round()}%';
        if (o > bestOdds) {
          bestOdds = o;
          best = t;
        }
      }
    }
    void mode(String m) => setState(() {
      _mode = m;
      _aim = null;
      _preview = null;
    });
    final target = _aim;

    final shots = catapultTargets(s, seat);
    if (_mode == 'catapult') {
      if (shots.isNotEmpty) {
        void fire(int t, String item) {
          _picked = null;
          mode('menu');
          _act(Action('fireCatapult', seat, target: t, item: item));
        }

        return _pickPanel(
          seat,
          title: 'Aim catapult',
          hint: _picked == null ? 'Choose a land within $catapultRange squares.' : 'Choose one piece to destroy. The rival keeps the land.',
          header: [_p('Spend ${costText(catapultPayment(p.stock, shotCost))} · ${p.stock.total - shotCost} goods left')],
          preview: (t) => [_p('From ${_tname(shots[t]!)} · ${shotOptions(s.territories[t]).join(', ')}')],
          lands: shots.keys.toSet(),
          start: shots.keys.first,
          confirmFirst: (_) => true,
          confirm: (t) => t < 0
              ? 'Choose a land'
              : _picked == null
              ? 'Choose ${_tname(t)}'
              : 'Destroy ${catapultHit(s.territories[t])} in ${_tname(t)}',
          onChoose: (t) => fire(t, catapultHit(s.territories[t])!),
          alternatives: (t) => [
            for (final item in shotOptions(s.territories[t]).skip(1)) ...[_gap(), TvButton('Destroy $item', icon: item, onPressed: () => fire(t, item))],
          ],
          onBack: () => mode('menu'),
          onCancel: () => mode('menu'),
          hl: (t) => Highlight(selectable: shots.keys.toSet(), target: t, arc: t == null ? null : (shots[t]!, t)),
        );
      }
      _mode = 'menu';
    }

    if (target == null && _mode == 'end') {
      return _Panel(
        [
          _who(
            seat,
            'End your turn?',
            spent
                ? null
                : left == 1
                ? 'You still have one attack.'
                : 'You still have $left attacks.',
          ),
          if (shots.isNotEmpty) _p('You can still fire your catapult.'),
          if (best != null) _p('Best odds: ${labels[best]} at ${_tname(best)}.'),
          TvButton('Keep playing', primary: true, focusNode: _primary, onPressed: () => mode('menu')),
          _gap(),
          TvButton('End turn anyway', onPressed: () => _act(Action('done', seat))),
          _gap(16),
          Standings(s),
        ],
        hl: Highlight(labels: labels),
        focus: _Focus.primary,
      );
    }

    if (target == null && _mode == 'menu') {
      final first = !spent && targets.isNotEmpty;
      return _Panel(
        [
          _who(seat, title, spent && shots.isEmpty ? 'Look over the map, then end your turn.' : null),
          if (first) ...[
            TvButton('Plan an attack', icon: 'swords', primary: true, focusNode: _primary, sub: 'Best odds ${labels[best]}', onPressed: () => mode('aim')),
            _gap(),
          ],
          if (s.settings.domination && mine.any((t) => s.territories[t].catapult)) ...[
            TvButton(
              'Aim catapult',
              icon: 'catapult',
              sub: s.conquest.firedCatapult
                  ? 'Already fired this turn'
                  : p.stock.total < shotCost
                  ? '${p.stock.total}/$shotCost goods'
                  : shots.isEmpty
                  ? 'No assets in range'
                  : 'Once per turn · $shotCost goods · no attack spent',
              focusNode: !first && shots.isNotEmpty ? _primary : null,
              onPressed: shots.isEmpty ? null : () => mode('catapult'),
            ),
            _gap(),
          ],
          if (canMoveStock) ...[TvButton('Move stockpile', icon: 'stockpile', sub: 'Uses an attack', onPressed: () => mode('stock')), _gap()],
          TvButton(
            'End turn',
            primary: !first && shots.isEmpty,
            focusNode: first || shots.isNotEmpty ? null : _primary,
            onPressed: () {
              if (bestOdds > 0 || shots.isNotEmpty) {
                mode('end');
              } else {
                _act(Action('done', seat));
              }
            },
          ),
          // The roster already shows every score. Call out the race when a
          // single capture could put someone over the finish line.
          Standings(s, closeRaceOnly: true),
        ],
        hl: Highlight(labels: labels),
        focus: _Focus.primary,
        // A click or tap on a land you can attack goes straight to its options.
        onPoint: (t) {
          if (!InputMode.keyboard.value && !spent && targets.contains(t)) {
            setState(() {
              _mode = 'aim';
              _aim = t;
            });
          }
          return false;
        },
      );
    }

    if (target == null && _mode == 'stock') {
      // Its own land is lit too: choosing it is another way not to move it.
      final opts = mine.toSet();
      var shown = <int>[];
      return _pickPanel(
        seat,
        title: 'Move your stockpile',
        hint: 'Uses one attack. The numbers are defense. Choose where it is to leave it there.',
        lands: opts,
        confirm: (t) => t < 0 ? 'Move stockpile' : (t == p.stockpile ? 'Leave it in ${_tname(t)}' : 'Move it to ${_tname(t)}'),
        onChoose: (t) {
          if (t == p.stockpile) return mode('menu');
          _mode = 'menu';
          _act(Action('moveStockpile', seat, territory: t));
        },
        onBack: () => mode('menu'),
        start: p.stockpile >= 0 ? p.stockpile : null,
        confirmFirst: (t) => t != p.stockpile,
        cancelLabel: "Don't move it",
        onCancel: () => mode('menu'),
        preview: (t) {
          final (view, lit) = _defenseWalk(t);
          shown = lit;
          return [view];
        },
        hl: (t) => Highlight(
          selectable: opts,
          selected: [?t],
          marked: [...shown, if (p.stockpile >= 0) p.stockpile],
          labels: _defenseLabels(mine),
          arrows: [if (t != null && p.stockpile >= 0 && t != p.stockpile) (p.stockpile, t, color)],
        ),
      );
    }

    if (target == null) {
      // Once per turn the cursor starts on the land with the best odds; after that it stays.
      int? start;
      if (_aimedTurn != _uiKey) {
        start = best;
        _aimedTurn = _uiKey;
      }
      var shown = <int>[];
      final panel = _pickPanel(
        seat,
        title: 'Choose a land to attack',
        hint: 'The numbers are your best odds.',
        lands: targets,
        confirm: (t) => t < 0 ? 'Choose' : 'Attack ${_tname(t)}…',
        onChoose: (t) => setState(() => _aim = t),
        onBack: () => mode('menu'),
        start: start,
        preview: (t) => [_attackStats(seat, t)],
        hl: (t) => Highlight(selectable: targets, labels: labels, marked: shown),
      );
      // Your own lands show their defense too (nothing to choose there).
      final under = _cursor;
      if (under >= 0 && !targets.contains(under) && s.territories[under].owner >= 0) {
        final parts = _defenseParts(under);
        panel.children.insert(2, _defenseView(under, parts, -1));
        return _Panel(
          panel.children,
          hl: Highlight(selectable: targets, labels: labels),
          focus: panel.focus,
          choosing: true,
          start: start,
          onPick: panel.onPick,
          onPoint: panel.onPoint,
        );
      }
      return panel;
    }

    // A target chosen: the attack, and forces to bring, with the focus in the panel.
    final options = _forceOptions(seat, target);
    if (_forceFor != target) {
      _forceFor = target;
      // Your borders alone when they can attack; otherwise a force must come.
      _force = options.indexWhere((o) => o.force == null);
    }
    if (_force >= options.length) _force = -1;
    final opt = _force >= 0 ? options[_force] : null;
    final defender = s.territories[target].owner;
    String pct(int a, int d) => '${(oddsFor(s.settings.chance, a, d) * 100).round()}%';

    void attack() {
      // Whatever happens, the next attack starts from the menu again.
      _aim = null;
      _mode = 'menu';
      _act(Action('plan', seat, target: target, force: opt?.force));
      // When no neighbor has to be asked, attack right away.
      final plan = s.conquest.plan;
      if (plan != null && plan.target == target && plan.allies.isEmpty) _act(Action('attack', seat));
    }

    // Which ones of a kind could come, and the ways each could come.
    List<int> forceKinds(String k) => [
      for (var i = 0; i < options.length; i++)
        if (options[i].force?.kind == k) i,
    ];
    String carryLabel(Force f) => switch (f.kind) {
      'horse' =>
        f.weaponFrom == null
            ? 'Just the horse'
            : f.weaponFrom == f.from
            ? 'The horse with its weapon'
            : 'The horse, picking up the weapon in ${_tname(f.weaponFrom!)}',
      'catapult' => 'The catapult',
      'boat' when f.catapult => 'The boat with the catapult',
      'boat' =>
        f.horse && f.weapon
            ? 'The boat with the horse and the weapon'
            : f.horse
            ? 'The boat with the horse'
            : f.weapon
            ? 'The boat with the weapon'
            : 'Just the boat',
      _ => 'The weapon',
    };
    String optionOdds(int i) {
      final x = previewAttack(s, seat, target, options[i].force);
      return x.possible ? '${x.attack} vs ${x.defense} · ${pct(x.attack, x.defense)}' : 'will fail';
    }

    final bring = _bring, bringFrom = _bringFrom;
    // Which one to bring: the crosshair on the map.
    if (bring != null && bringFrom == null) {
      final idx = forceKinds(bring);
      final sources = {for (final i in idx) options[i].force!.from};
      final noun = bring == 'boat' ? 'boat' : bring;
      return _pickPanel(
        seat,
        title: 'Which $noun?',
        hint: 'To attack ${_tname(target)}.',
        lands: sources,
        confirm: (t) => t < 0 ? 'This $noun' : 'The $noun in ${_tname(t)}',
        onChoose: (t) {
          final ways = [
            for (final i in idx)
              if (options[i].force!.from == t) i,
          ];
          setState(() {
            if (ways.length == 1) {
              _force = ways.first;
              _bring = null;
            } else {
              _bringFrom = t;
            }
          });
        },
        onBack: () => setState(() => _bring = null),
        start: sources.first,
        preview: (t) {
          final ways = [
            for (final i in idx)
              if (options[i].force!.from == t) i,
          ];
          return [for (final i in ways) _p('${carryLabel(options[i].force!)}: ${optionOdds(i)}', tSmall)];
        },
        hl: (t) {
          final ways = t == null
              ? <int>[]
              : [
                  for (final i in idx)
                    if (options[i].force!.from == t) i,
                ];
          final (marked, arrows) = ways.isEmpty
              ? (const <int>[], const <(int, int, Color)>[])
              : _forcePath(options[ways.first].force, to: target, color: color);
          return Highlight(selectable: sources, target: target, selected: [?t], marked: marked, arrows: arrows);
        },
      );
    }
    // What it carries: one button each, with its odds.
    if (bring != null && bringFrom != null) {
      final ways = [
        for (final i in forceKinds(bring))
          if (options[i].force!.from == bringFrom) i,
      ];
      final focused = ways.contains(_preview == null ? -1 : int.tryParse(_preview!) ?? -1) ? int.parse(_preview!) : ways.first;
      return _Panel(
        [
          _who(seat, 'From ${_tname(bringFrom)}', 'What does it bring?'),
          for (var k = 0; k < ways.length; k++) ...[
            TvButton(
              carryLabel(options[ways[k]].force!),
              icon: bring,
              sub: optionOdds(ways[k]),
              focusNode: k == 0 ? _first : null,
              selected: InputMode.touch.value && focused == ways[k],
              onPreview: () {
                if (_preview != '${ways[k]}') setState(() => _preview = '${ways[k]}');
              },
              onPressed: () => setState(() {
                _force = ways[k];
                _bring = null;
                _bringFrom = null;
                _preview = null;
              }),
            ),
            _gap(6),
          ],
          _gap(),
          TvButton('Back', onPressed: () => setState(() => _bringFrom = null)),
        ],
        hl: Highlight(
          target: target,
          marked: _forcePath(options[focused].force).$1,
          arrows: _forcePath(options[focused].force, to: target, color: color).$2,
        ),
        focus: _Focus.first,
      );
    }

    final pv = opt == null ? null : previewAttack(s, seat, target, opt.force);
    final children = <Widget>[
      _who(seat, 'Attack ${_tname(target)}'),
      if (pv != null) _vsView(pv.attack, pv.defense, failure: pv.possible ? null : 'Will fail'),
      if (opt?.force != null) _p('Bringing: ${carryLabel(opt!.force!).replaceFirst('Just the', 'the').toLowerCase()} from ${_tname(opt.force!.from)}.', tSmall),
      if (opt == null) _p('None of your lands touch it: bring a force.', tSmall),
    ];
    if (pv != null && pv.allies.isNotEmpty) {
      final names = pv.allies.map((a) => _lordName(a.player)).join(' and ');
      final sum = pv.allies.fold<int>(0, (n, a) => n + a.strength);
      children.add(
        _p(
          '$names ${pv.allies.length > 1 ? 'border' : 'borders'} it too (+$sum) and will choose a side: '
          '${pct(pv.attack + sum, pv.defense)} if they help you, ${pct(pv.attack, pv.defense + sum)} if they help ${_lordName(defender)}.',
        ),
      );
    }
    children.addAll([TvButton('Attack!', icon: 'swords', primary: true, focusNode: _primary, onPressed: pv != null && pv.possible ? attack : null), _gap()]);
    for (final (k, label) in const [('horse', 'Bring a horse'), ('weapon', 'Bring a weapon'), ('catapult', 'Bring a catapult'), ('boat', 'Bring a boat')]) {
      final idx = forceKinds(k);
      if (idx.isEmpty) continue;
      var best = 0;
      for (final i in idx) {
        best = math.max(best, options[i].bonus);
      }
      children.addAll([
        TvButton(
          label,
          icon: k,
          sub: best > 0 ? 'up to +$best' : 'moves in if you win',
          selected: opt?.force?.kind == k,
          onPressed: () => setState(() => _bring = k),
        ),
        _gap(6),
      ]);
    }
    if (opt?.force != null && options.any((o) => o.force == null)) {
      children.addAll([TvButton('Bring nothing', onPressed: () => setState(() => _force = options.indexWhere((o) => o.force == null))), _gap(6)]);
    }
    if (pv != null) children.add(_outcomeView(target, opt!.force, pv.possible ? oddsFor(s.settings.chance, pv.attack, pv.defense) : 0));
    children.add(
      TvButton(
        'Back to the map',
        onPressed: () => setState(() {
          _aim = null;
          _mode = 'aim';
        }),
      ),
    );
    return _Panel(
      children,
      hl: Highlight(
        selectable: targets,
        target: target,
        labels: labels,
        marked: _forcePath(opt?.force).$1,
        arrows: _forcePath(opt?.force, to: target, color: color).$2,
      ),
      focus: _Focus.primary,
      onPoint: (t) {
        // A click or tap on the water or another land starts over.
        if (t != target) mode(t < 0 ? 'menu' : 'aim');
        return false;
      },
      onPick: (_) => _focusPrimary(),
    );
  }

  /// Where a force comes from, for the map: the lands it starts in or passes
  /// through (marked), and arrows along its route: a horse's jump through
  /// your border land, a weapon picked up on the way, a boat over the water.
  (List<int>, List<(int, int, Color)>) _forcePath(Force? f, {int to = -1, Color color = accent}) {
    if (f == null) return (const [], const []);
    final marked = <int>[f.from, if (f.via != null) f.via!, if (f.weaponFrom != null && f.weaponFrom != f.from && f.weaponFrom != f.via) f.weaponFrom!];
    if (to < 0) return (marked, const []);
    final arrows = <(int, int, Color)>[
      if (f.via != null) ...[(f.from, f.via!, color), (f.via!, to, color)] else (f.from, to, color),
      if (f.weaponFrom != null && f.weaponFrom != f.from && f.weaponFrom != f.via) (f.weaponFrom!, f.via ?? to, const Color(0xffffe7a8)),
    ];
    return (marked, arrows);
  }

  _Panel _renderAlly(int seat) {
    final plan = s.conquest.plan!;
    final attacker = currentPlayer(s);
    final entry = plan.allies.firstWhere((a) => a.player == seat);
    final pv = previewAttack(s, attacker, plan.target, plan.force);
    var att = pv.attack, def = pv.defense;
    for (final a in plan.allies) {
      if (a.side == 'attacker') att += a.strength;
      if (a.side == 'defender') def += a.strength;
    }
    final attName = _lordName(attacker), defName = _lordName(plan.defender);
    String outcome(int a, int d) {
      final odds = oddsFor(s.settings.chance, a, d);
      final verdict = odds >= 1
          ? '$attName wins'
          : odds <= 0
          ? (plan.defender < 0 ? 'the locals hold' : '$defName holds')
          : '${(odds * 100).round()}% for $attName';
      return '$a vs $d · $verdict';
    }

    return _Panel(
      [
        _who(
          seat,
          '${_player(seat).name}, choose a side',
          '$attName is attacking ${_tname(plan.target)}${plan.defender < 0 ? ', unclaimed land' : ', held by $defName'}. Your lands next to it add +${entry.strength} to whichever side you join.',
        ),
        _vsView(att, def, attackLabel: attName),
        TvButton(
          'Help $attName',
          sub: outcome(att + entry.strength, def),
          focusNode: _first,
          onPressed: () => _act(Action('ally', seat, side: 'attacker')),
        ),
        _gap(),
        TvButton(
          'Help $defName',
          sub: outcome(att, def + entry.strength),
          onPressed: () => _act(Action('ally', seat, side: 'defender')),
        ),
        _gap(),
        TvButton(
          'Stay out',
          sub: outcome(att, def),
          onPressed: () => _act(Action('ally', seat, side: 'neutral')),
        ),
      ],
      hl: Highlight(
        target: plan.target,
        marked: _forcePath(plan.force).$1,
        arrows: _forcePath(plan.force, to: plan.target, color: _color(attacker)).$2,
      ),
      focus: _Focus.first,
      onPick: (_) => _first.requestFocus(),
    );
  }

  // ---------------------------------------------------------------------------
  // Overlays

  /// With several people at the TV, each turn starts with "pass the remote".
  (int, String)? _handoffSeat() {
    final act = _acting();
    if (act == null || _harvest != null || _humans < 2 || act.role == 'trade' || act.role == 'ally') return null;
    final key = '${s.phase}:${s.year}:${s.turn}:${act.seat}:${act.role}';
    if (act.seat == _lastSeat || _handoffDone == key) return null;
    return (act.seat, key);
  }

  Widget _card(List<Widget> children, {double width = 460}) => overlayCard(children, width: width);

  Widget _badge(String icon, Color color) => Center(
    child: Container(
      width: 64,
      height: 64,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Center(child: GameIcon(icon, size: 34, color: const Color(0xff10202a))),
    ),
  );

  /// What changed since `seat` last played: battles (with both sides named),
  /// cities built and lords knocked out. Lord names in their own colors.
  List<List<InlineSpan>> _recap(int seat) {
    final since = _seenBy[seat] ?? _openedAt;
    InlineSpan lord(int p) => p == seat
        ? const TextSpan(
            text: 'you',
            style: TextStyle(fontWeight: FontWeight.w700),
          )
        : TextSpan(
            text: _lordName(p),
            style: TextStyle(fontWeight: FontWeight.w700, color: p < 0 ? muted : _color(p)),
          );
    TextSpan t(String x) => TextSpan(text: x);
    final out = <List<InlineSpan>>[];
    for (final le in s.log) {
      final e = le.event;
      if (le.n <= since) continue;
      switch (e.kind) {
        case 'battle':
          final a = e.i('attacker'), d = e.i('defender');
          out.add([
            lord(a),
            t(' attacked '),
            if (d >= 0) ...[lord(d), t(' at ')] else t('the open land of '),
            t(_tname(e.i('target'))),
            t(e.b('won') ? ' and took it' : (a == seat ? ' and were held off' : ' and was held off')),
            if (e.b('won') && e.stock('looted') != null) t(d == seat ? ', with your stockpile' : ', with a stockpile'),
          ]);
        case 'catapult':
          out.add([lord(e.i('player')), t(' built a catapult')]);
        case 'shot':
          out.add([lord(e.i('player')), t(' destroyed a ${e.s('item')} in ${_tname(e.i('target'))}')]);
        case 'build' when e.s('item') == 'city':
          out.add([lord(e.i('player')), t(' built a city in '), t(_tname(e.i('territory')))]);
        case 'eliminated':
          out.add([lord(e.i('player')), t(' ${e.i('player') == seat ? 'are' : 'is'} out of the game')]);
      }
    }
    return out;
  }

  Widget _handoffView(int seat, String key) {
    final p = _player(seat);
    final what = _acting()?.role == 'place'
        ? (s.year == 1 ? 'Your first harvest is in: choose where to keep your stockpile.' : 'You have goods but no stockpile: choose where to keep it.')
        : "It's your turn: ${phaseNames[s.phase]!.toLowerCase()}.";
    final recap = _recap(seat);
    return _card([
      _badge('shield', lordFill(p.color)),
      Text(InputMode.keyboard.value ? 'PASS THE REMOTE' : 'PASS THE DEVICE', textAlign: TextAlign.center, style: tSmall.copyWith(letterSpacing: 1.5)),
      const SizedBox(height: 4),
      Text("${p.name}'s turn", textAlign: TextAlign.center, style: tTitle.copyWith(fontSize: 26)),
      const SizedBox(height: 8),
      Text(what, textAlign: TextAlign.center, style: tMuted),
      if (recap.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('SINCE YOUR LAST TURN', style: tSmall.copyWith(letterSpacing: 1)),
        const SizedBox(height: 2),
        if (recap.length > 10) Text('…and ${recap.length - 10} earlier', style: tSmall),
        for (final r in recap.length > 10 ? recap.sublist(recap.length - 10) : recap)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text.rich(
              TextSpan(
                style: tSmall.copyWith(color: textColor),
                children: [
                  const TextSpan(text: '• '),
                  ...r,
                ],
              ),
            ),
          ),
      ],
      const SizedBox(height: 18),
      TvButton(
        "I'm ${p.name}, let's go",
        primary: true,
        autofocus: true,
        onPressed: () {
          setState(() {
            _handoffDone = key;
            _seenBy[seat] = s.eventCount - 1;
            _watching = seat;
            _lastSeat = seat;
            _focusKey = '';
          });
        },
      ),
      const SizedBox(height: 10),
      TvButton(
        '${p.name} has left: let the computer play',
        icon: 'computer',
        onPressed: () {
          setState(() => _handoffDone = key);
          _act(Action('setAi', seat, ai: true));
        },
      ),
    ]);
  }

  Widget _gameOverView() {
    final w = s.winner;
    final win = s.log.reversed.where((e) => e.event.kind == 'win').firstOrNull?.event;
    return _card([
      _badge('city', w >= 0 ? _color(w) : accent),
      Text('VICTORY', textAlign: TextAlign.center, style: tSmall.copyWith(letterSpacing: 1.5)),
      const SizedBox(height: 4),
      Text(w >= 0 ? '${_lordName(w)} rules the land!' : 'Game over', textAlign: TextAlign.center, style: tTitle.copyWith(fontSize: 26)),
      if (win != null) ...[
        const SizedBox(height: 8),
        Text(win.s('reason') == 'last lord standing' ? 'Last lord standing.' : 'Won with ${win.s('reason')}.', textAlign: TextAlign.center, style: tMuted),
      ],
      const SizedBox(height: 18),
      TvButton('Play again (new map)', primary: true, autofocus: true, focusNode: _playAgain, onPressed: widget.onRematch),
      const SizedBox(height: 10),
      TvButton(
        'Look at the map',
        onPressed: () => setState(() {
          _gameOver = false;
          _focusKey = '';
        }),
      ),
      const SizedBox(height: 10),
      TvButton('Back to the title', onPressed: widget.onExit),
      _gap(16),
      Text('HOW WAS THIS GAME?', textAlign: TextAlign.center, style: tSmall.copyWith(letterSpacing: 1)),
      _gap(6),
      if (_rated != null)
        Text(_ratedNote, textAlign: TextAlign.center, style: tMuted)
      else
        RatingRow(value: null, onChanged: _rateGame),
      if (_rateError case final e?) ...[_gap(6), Text(e, textAlign: TextAlign.center, style: tSmall.copyWith(color: danger))],
      _gap(18),
      Standings(s),
    ]);
  }

  /// A rating at the end of the game. On the web page (and in test builds) a
  /// 2, 3 or 4 is sent at once; a 1 or a 5 opens the card to say why. A store
  /// build sends nothing without the player pressing Send, so there any
  /// rating opens the card: see [sendsOnOneTap].
  Future<void> _rateGame(int rating) async {
    if (!sendsOnOneTap || rating == 1 || rating == 5) {
      setState(() {
        _feedback = rating;
        _feedbackAtEnd = true;
      });
      return;
    }
    setState(() {
      _rated = rating;
      _ratedNote = 'Sending…';
      _rateError = null;
    });
    // The row it had focus in is gone: on to Play again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _playAgain.context != null) _playAgain.requestFocus();
    });
    final sent = await sendFeedback(feedbackText('', rating, _gameDetails), rating: rating, play: widget.session.play?.shared);
    if (!mounted) return;
    setState(() {
      if (sent.error case final e?) {
        _rated = null;
        _rateError = e;
      } else {
        _ratedNote = 'Rated $rating of 5. $feedbackThanks';
      }
    });
  }

  String get _gameDetails => gameDetails(s, online: widget.session is NetSession);

  Widget _feedbackView() => _card([
    FeedbackForm(
      rating: _feedback == 0 ? null : _feedback,
      details: _gameDetails,
      play: widget.session.play?.shared,
      onDone: (rating, sent) => setState(() {
        if (sent && _feedbackAtEnd) {
          _rated = rating ?? 0;
          _ratedNote = rating == null ? feedbackThanks : 'Rated $rating of 5. $feedbackThanks';
          _rateError = null;
        }
        _feedback = null;
        _feedbackAtEnd = false;
      }),
    ),
  ]);

  Widget _menuView() {
    final alive = s.players.where((p) => p.alive).toList();
    return _card([
      Text('Menu', style: tTitle.copyWith(fontSize: 24)),
      const SizedBox(height: 4),
      Text('Game ${s.settings.seed}', style: tSmall),
      const SizedBox(height: 12),
      Text('GAME SETTINGS', style: tSmall.copyWith(letterSpacing: 1)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 22,
        runSpacing: 4,
        children: [
          for (final (label, value) in settingsRows(s.settings))
            Text.rich(
              TextSpan(
                text: '$label  ',
                style: tMuted,
                children: [TextSpan(text: value, style: tBody)],
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(levelHelp[s.settings.level]!, style: tSmall),
      if (s.settings.domination) ...[const SizedBox(height: 12), Standings(s)],
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: TvButton('Resume', primary: true, autofocus: true, onPressed: _back)),
          const SizedBox(width: 10),
          Expanded(child: TvButton('How to play', onPressed: () => setState(() => _rules = true))),
          const SizedBox(width: 10),
          Expanded(
            child: TvButton(
              'Send feedback',
              onPressed: () => setState(() {
                _feedback = 0;
                _feedbackAtEnd = false;
              }),
            ),
          ),
        ],
      ),
      if (widget.session.onlineCode case final code?) ...[
        const SizedBox(height: 14),
        Text('ONLINE · JOIN WITH CODE $code', style: tSmall.copyWith(letterSpacing: 1, color: accent)),
      ] else if (widget.onOnline case final online?) ...[
        const SizedBox(height: 10),
        TvButton(
          _goingOnline ? 'Going online…' : 'Play online',
          sub: _onlineError ?? 'Others join from their own devices with a code',
          icon: 'person',
          onPressed: _goingOnline
              ? null
              : () async {
                  setState(() {
                    _goingOnline = true;
                    _onlineError = null;
                  });
                  final err = await online();
                  if (mounted) {
                    setState(() {
                      _goingOnline = false;
                      _onlineError = err;
                    });
                  }
                },
        ),
      ],
      const SizedBox(height: 14),
      Text('WHO PLAYS EACH LORD', style: tSmall.copyWith(letterSpacing: 1)),
      const SizedBox(height: 6),
      if (widget.session case final NetSession net)
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            for (final p in alive)
              SizedBox(
                width: alive.length > 4 ? 335 : 508,
                child: TvButton(
                  p.name,
                  dots: [lordFill(p.color)],
                  sub: net.playedBy(p.id),
                  onPressed: () => net.controls(p.id) ? net.release(p.id) : net.take(p.id),
                ),
              ),
          ],
        )
      else
        // More than four lords go in two columns, so the menu still fits the screen.
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            for (final p in alive)
              SizedBox(
                width: alive.length > 4 ? 335 : 508,
                child: TvSpinner<bool>(
                  label: p.name,
                  dot: lordFill(p.color),
                  values: const [false, true],
                  value: p.ai,
                  show: (ai) => ai ? 'Computer' : 'Person',
                  onChanged: (ai) => _act(Action('setAi', p.id, ai: ai)),
                ),
              ),
          ],
        ),
      const SizedBox(height: 14),
      Text('SOUND', style: tSmall.copyWith(letterSpacing: 1)),
      const SizedBox(height: 6),
      const SoundSettings(row: true),
      const SizedBox(height: 6),
      const MusicSettings(),
      const SizedBox(height: 6),
      const SpeedSettings(),
      if (desktop) ...[const SizedBox(height: 6), const HoverSettings()],
      const SizedBox(height: 14),
      Text('SHARING', style: tSmall.copyWith(letterSpacing: 1)),
      const SizedBox(height: 6),
      const SharingSettings(),
      const SizedBox(height: 8),
      TvButton('Leave this game', onPressed: widget.onExit),
    ], width: alive.length > 4 ? 732 : 560);
  }

  Widget _bannerView(_Banner b) => IgnorePointer(
    child: Align(
      alignment: const Alignment(-0.35, -0.2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xf00e2833),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: b.color, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: b.color, shape: BoxShape.circle),
              child: Center(child: GameIcon(b.icon, size: 30, color: const Color(0xff10202a))),
            ),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(b.title, style: tTitle.copyWith(fontSize: 24)),
                Text(b.sub, style: tMuted),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _BackIntent extends Intent {
  const _BackIntent();
}
