// Lords of Llewsac for Android TV: the web game's rules and computer lords, ported to
// Dart, with a screen and controls made for a TV and its remote.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;

import 'engine/rules.dart';
import 'engine/types.dart';
import 'net/net_game.dart';
import 'net/relay.dart';
import 'net/room.dart' show Room;
import 'net/ws_relay.dart';
import 'platform/platform.dart' show releaseLabel, setIdle;
import 'ui/feedback.dart';
import 'ui/game_screen.dart';
import 'ui/join_screen.dart';
import 'ui/net_session.dart';
import 'ui/perf.dart';
import 'ui/privacy.dart';
import 'ui/rules_view.dart';
import 'ui/saves_screen.dart';
import 'ui/session.dart';
import 'ui/sound.dart';
import 'ui/setup_screen.dart';
import 'ui/store.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await Store.init();
  await Sound.init();
  InputMode.init();
  Perf.start();
  runApp(const ConquestApp());
}

class ConquestApp extends StatelessWidget {
  const ConquestApp({super.key});
  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Lords of Llewsac',
    color: accent,
    debugShowCheckedModeBanner: false,
    // In a browser Flutter's arrows scroll; here, as in the apps, they move the focus.
    shortcuts: {
      ...WidgetsApp.defaultShortcuts,
      const SingleActivator(LogicalKeyboardKey.arrowUp): const DirectionalFocusIntent(TraversalDirection.up),
      const SingleActivator(LogicalKeyboardKey.arrowDown): const DirectionalFocusIntent(TraversalDirection.down),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): const DirectionalFocusIntent(TraversalDirection.left),
      const SingleActivator(LogicalKeyboardKey.arrowRight): const DirectionalFocusIntent(TraversalDirection.right),
    },
    textStyle: const TextStyle(fontFamily: 'Roboto', color: textColor, fontSize: 15),
    pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) => PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (context, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
    builder: (context, child) => DesignScale(child: child!),
    home: const Home(),
  );
}

/// Keep TV geometry, but let phones use their logical pixels and tablets
/// show more board and controls. Keep the same subtree through rotation.
class DesignScale extends StatelessWidget {
  final Widget child;
  const DesignScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: bg,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final mq = MediaQuery.of(context);
          final size = box.biggest;
          if (size.isEmpty) return const SizedBox.shrink();
          final portrait = size.height > size.width;
          final compact = size.shortestSide < 540;
          final scale = portrait
              ? size.width / size.width.clamp(360.0, 680.0)
              : compact
              ? math.min(1.0, math.min(size.width / 740, size.height / 350))
              : math.min(size.width / 960, size.height / 540);
          final design = size / scale;
          return FittedBox(
            child: SizedBox.fromSize(
              size: design,
              child: MediaQuery(
                data: mq.copyWith(size: design, devicePixelRatio: mq.devicePixelRatio * scale),
                child: child,
              ),
            ),
          );
        },
      ),
    ),
  );
}

enum _Screen { title, games, setup, game, join, rejoining }

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  var _screen = _Screen.title;
  Session? _session;
  bool _rules = false;
  final _rulesButton = FocusNode(debugLabel: 'how to play');

  /// The feedback card, over the title screen.
  bool _feedback = false;
  final _feedbackButton = FocusNode(debugLabel: 'send feedback');

  /// Tim's answers to this player's feedback, shown once on the title screen.
  var _replies = const <FeedbackReply>[];

  /// The question a tester is asked once, over the title screen.
  bool _asking = false;
  Lobby _lobby = Store.loadLobby();

  final _gamesKey = GlobalKey<SavedGamesScreenState>();
  final _joinKey = GlobalKey<JoinScreenState>();

  /// The code of the online game to go back into, if there is one.
  String? get _liveCode => Store.onlineGame?.live == true ? Store.onlineGame!.room.code : null;

  /// Why going back into the online game didn't work, for the title screen.
  String? _rejoinNote;

  /// Back to the title with focus where it was, not lost with the rules.
  void _closeRules() {
    setState(() => _rules = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _rulesButton.requestFocus());
  }

  /// Back to the title with focus on the button that opened the card.
  void _closeFeedback() {
    setState(() => _feedback = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _feedbackButton.requestFocus());
  }

  /// Shows Tim's answers, if there are any, and tells revision they were.
  Future<void> _readReplies() async {
    final replies = await feedbackReplies();
    if (!mounted || replies.isEmpty) return;
    setState(() => _replies = replies);
  }

  void _closeReplies() {
    feedbackHeard([for (final r in _replies) r.id]);
    setState(() => _replies = const []);
  }

  /// Finds out whether this is a test build, which asks its player to share.
  Future<void> _findChannel() async {
    Store.channel = await Store.findChannel();
    if (mounted && Store.askToShare && !perfDemo) setState(() => _asking = true);
  }

  void _answerSharing(bool yes) {
    Store.sharing = yes;
    setState(() => _asking = false);
  }

  @override
  void initState() {
    super.initState();
    _readReplies();
    _findChannel();
    if (perfDemo) {
      // Profiling: seven computer lords on a large map, not saved.
      final settings = Settings(
        level: 4,
        selection: 'deal',
        seed: randomSeed(),
        map: MapChoice(size: 'large'),
      );
      _session = Session(createGame(settings, [for (var i = 0; i < 7; i++) PlayerSetup(colors[i].name, i, !(perfIdle && i == 0))]));
      _screen = _Screen.game;
      return;
    }
    // The app closed in the middle of an online game (an iPad put away, a TV
    // switched off): go straight back in, if it was recent.
    final og = Store.onlineGame;
    if (og != null && og.live && DateTime.now().millisecondsSinceEpoch - og.at < const Duration(hours: 12).inMilliseconds) _rejoin();
  }

  /// Back into the online game this device was in.
  Future<void> _rejoin() async {
    final og = Store.onlineGame;
    if (og == null) return;
    setState(() {
      _screen = _Screen.rejoining;
      _rejoinNote = null;
    });
    try {
      final net = await NetGame.rejoin(WsRelay.conquest, Store.deviceIdIn(og.room.code), Store.deviceName, og.room);
      if (!mounted || _screen != _Screen.rejoining) return net.end();
      _play(net, id: og.savedId);
    } on RelayError catch (e) {
      if (!mounted || _screen != _Screen.rejoining) return;
      setState(() {
        _screen = _Screen.title;
        _rejoinNote = e.reason == 'no-room' ? 'Not open now: the device that hosts it can open it again' : e.message;
      });
    }
  }

  /// Play an online game, keeping it to go back into if the app closes.
  void _play(NetGame net, {String? id}) {
    Store.keepDeviceId(net.code, net.me);
    void keep(Room room) => Store.onlineGame = OnlineGame(room, id, DateTime.now().millisecondsSinceEpoch);
    net.onSave = keep;
    if (net.room case final room?) keep(room);
    _session?.dispose();
    setState(() {
      _session = NetSession(net, id: id);
      _screen = _Screen.game;
    });
  }

  @override
  void dispose() {
    _rulesButton.dispose();
    _feedbackButton.dispose();
    super.dispose();
  }

  void _start(Lobby lobby) {
    Store.saveLobby(lobby);
    _session?.dispose();
    final state = createGame(lobby.settings.copy(), lobby.players);
    final id = Store.newGame(state);
    setState(() {
      _session = Session(state, id: id);
      _screen = _Screen.game;
    });
  }

  void _open(SavedGame g) {
    final saved = Store.loadGame(g.id);
    if (saved == null) {
      Store.deleteGame(g.id);
      return setState(() => _screen = _Screen.title);
    }
    _session?.dispose();
    setState(() {
      _session = Session(saved, id: g.id);
      _screen = _Screen.game;
    });
  }

  /// Host the game in progress online, under a code others join with.
  Future<String?> _online() async {
    final s = _session;
    if (s == null || s is NetSession) return null;
    try {
      // Under the code it had last time, so the devices that played it find it again.
      final before = Store.onlineGame;
      final code = before != null && before.savedId == s.id ? before.room.code : null;
      final net = await NetGame.hostGame(WsRelay.conquest, Store.deviceIdIn(code), Store.deviceName, s.state, code: code);
      if (!mounted || !identical(_session, s)) {
        net.end();
        return null;
      }
      _play(net, id: s.id);
      return null;
    } on RelayError catch (e) {
      return e.message;
    }
  }

  /// Play a game hosted on another device.
  void _joined(NetGame net) => _play(net);

  /// Leaving a game goes straight to the title: the game is kept to continue.
  void _exit() {
    // Online, this device's lords go to the computer (a host hands hosting on).
    if (_session case final NetSession n) {
      n.net.leave();
      // Left on purpose: not to go back into, but its code is kept for next time.
      if (Store.onlineGame case final og?) Store.onlineGame = OnlineGame(og.room, og.savedId, og.at, left: true);
    }
    _session?.dispose();
    setState(() {
      _session = null;
      _screen = _Screen.title;
    });
  }

  void _new() {
    setState(() {
      _lobby = Store.loadLobby();
      _screen = _Screen.setup;
    });
  }

  void _title() => setState(() => _screen = _Screen.title);

  /// Same lords and settings, new map.
  void _rematch() {
    _lobby.settings.seed = randomSeed();
    _start(_lobby);
  }

  @override
  Widget build(BuildContext context) {
    // A web page reloads to a new version only from the title screen.
    final card = _rules || _feedback || _asking || _replies.isNotEmpty;
    setIdle(_screen == _Screen.title && !card);
    Widget body;
    switch (_screen) {
      case _Screen.title:
        body = PopScope(
          canPop: !card,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_replies.isNotEmpty) return _closeReplies();
            if (_feedback) return _closeFeedback();
            if (_rules) return _closeRules();
            _answerSharing(false); // leaving without an answer is a no
          },
          child: Stack(
            children: [
              ExcludeFocus(
                excluding: card,
                child: TitleScreen(
                  games: Store.games(),
                  onOpen: _open,
                  onGames: () => setState(() => _screen = _Screen.games),
                  onNew: _new,
                  onRules: () => setState(() => _rules = true),
                  onJoin: () => setState(() => _screen = _Screen.join),
                  rulesFocus: _rulesButton,
                  onFeedback: () => setState(() => _feedback = true),
                  feedbackFocus: _feedbackButton,
                  online: _liveCode,
                  onlineNote: _rejoinNote,
                  onRejoin: _rejoin,
                ),
              ),
              if (kReleaseMode)
                Positioned(
                  right: 18,
                  bottom: 6,
                  // Over the picture, so a shadow keeps it readable.
                  child: IgnorePointer(
                    child: Text(releaseLabel, style: tSmall.copyWith(shadows: const [Shadow(color: Color(0xcc000000), blurRadius: 4)])),
                  ),
                ),
              if (_rules) RulesView(onClose: _closeRules),
              if (_feedback) overlayCard([FeedbackForm(details: appDetails, onDone: (_, _) => _closeFeedback())]),
              if (_asking && !_rules && !_feedback && _replies.isEmpty) overlayCard(askToShare(context, _answerSharing)),
              if (_replies.isNotEmpty && !_rules && !_feedback) overlayCard(repliesCard(_replies, _closeReplies)),
            ],
          ),
        );
      case _Screen.setup:
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _screen = _Screen.title);
          },
          child: SetupScreen(lobby: _lobby, onStart: _start, onBack: () => setState(() => _screen = _Screen.title)),
        );
      case _Screen.games:
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _gamesKey.currentState?.back() != true) _title();
          },
          child: SavedGamesScreen(key: _gamesKey, onOpen: _open, onBack: _title),
        );
      case _Screen.rejoining:
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _title();
          },
          child: Center(
            child: SizedBox(
              width: fitWidth(context, 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Back to game ${Store.onlineGame?.room.code ?? ''}…', style: tTitle, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  TvButton('Cancel', autofocus: true, onPressed: _title),
                ],
              ),
            ),
          ),
        );
      case _Screen.join:
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _joinKey.currentState?.back();
          },
          child: JoinScreen(key: _joinKey, onPlay: _joined, onBack: _title),
        );
      case _Screen.game:
        final s = _session!;
        body = GameScreen(key: ObjectKey(s), session: s, onExit: _exit, onRematch: _rematch, onOnline: s.id != null && s is! NetSession ? _online : null);
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(center: Alignment(0.4, -0.75), radius: 1.3, colors: [Color(0xff174452), bg]),
      ),
      // Esc on a keyboard and B on a game controller do what the remote's Back does.
      child: Shortcuts(
        shortcuts: {
          ...wasdShortcuts,
          const SingleActivator(LogicalKeyboardKey.escape): const _BackIntent(),
          const SingleActivator(LogicalKeyboardKey.backspace): const _BackIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonB): const _BackIntent(),
        },
        child: Actions(
          actions: {_BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) => Navigator.maybePop(context))},
          child: KeyedSubtree(key: ValueKey(_screen), child: body),
        ),
      ),
    );
  }
}

class _BackIntent extends Intent {
  const _BackIntent();
}
