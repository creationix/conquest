// Conquest for Android TV: the web game's rules and computer lords, ported to
// Dart, with a screen and controls made for a TV and its remote.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Action;

import 'engine/rules.dart';
import 'engine/types.dart';
import 'net/net_game.dart';
import 'net/relay.dart';
import 'net/ws_relay.dart';
import 'ui/game_screen.dart';
import 'ui/join_screen.dart';
import 'ui/net_session.dart';
import 'ui/perf.dart';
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
    title: 'Conquest',
    color: accent,
    debugShowCheckedModeBanner: false,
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

/// Lays the game out on a 960x540 screen (a 1080p TV at 2x) and scales it to
/// fit the window, letterboxed. On a TV that is exactly 1:1; on a Mac any
/// window size shows the same game, bigger or smaller. Held upright (a phone
/// in portrait), it is laid out 440 wide and as tall as the screen's shape.
class DesignScale extends StatelessWidget {
  static const landscape = Size(960, 540);
  static const portraitWidth = 440.0;
  final Widget child;
  const DesignScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    if (size.isEmpty) return child;
    final design = size.height > size.width ? Size(portraitWidth, portraitWidth * size.height / size.width) : landscape;
    final scale = math.min(size.width / design.width, size.height / design.height);
    // Within 2% of the design (a TV): leave it untouched.
    if ((scale - 1).abs() < 0.02) return child;
    return ColoredBox(
      color: bg,
      child: Center(
        child: SizedBox(
          width: design.width * scale,
          height: design.height * scale,
          child: FittedBox(
            child: SizedBox.fromSize(
              size: design,
              child: MediaQuery(
                // Rasterize the map at the window's real resolution, not the design's.
                data: mq.copyWith(size: design, devicePixelRatio: mq.devicePixelRatio * scale),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _Screen { title, games, setup, game, leaving, replacing, join }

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
  Lobby _lobby = Store.loadLobby();

  /// The game the save prompt is about, when leaving one or starting another.
  SavedGame? _prompted;
  final _promptKey = GlobalKey<SavePromptState>();
  final _gamesKey = GlobalKey<SavedGamesScreenState>();
  final _joinKey = GlobalKey<JoinScreenState>();

  /// Back to the title with focus where it was, not lost with the rules.
  void _closeRules() {
    setState(() => _rules = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _rulesButton.requestFocus());
  }

  @override
  void initState() {
    super.initState();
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
    }
  }

  @override
  void dispose() {
    _rulesButton.dispose();
    super.dispose();
  }

  void _start(Lobby lobby) {
    Store.saveLobby(lobby);
    _session?.dispose();
    final state = createGame(lobby.settings.copy(), [for (final p in lobby.players) PlayerSetup(p.name, p.color, p.ai)]);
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
      final net = await NetGame.hostGame(WsRelay.conquest, Store.deviceId, Store.deviceName, s.state);
      if (!mounted || !identical(_session, s)) {
        net.end();
        return null;
      }
      s.dispose();
      setState(() => _session = NetSession(net, id: s.id));
      return null;
    } on RelayError catch (e) {
      return e.message;
    }
  }

  /// Play a game hosted on another device.
  void _joined(NetGame net) {
    _session?.dispose();
    setState(() {
      _session = NetSession(net);
      _screen = _Screen.game;
    });
  }

  /// Leaving a game that isn't saved asks whether to save it.
  void _exit() {
    // Online, this device's lords go to the computer (a host hands hosting on).
    if (_session case final NetSession n) n.net.leave();
    final id = _session?.id;
    _session?.dispose();
    final game = Store.games().where((g) => g.id == id).firstOrNull;
    setState(() {
      _session = null;
      _prompted = game;
      _screen = game != null && !game.named ? _Screen.leaving : _Screen.title;
    });
  }

  /// A new game first asks about the game that isn't saved, if there is one.
  void _new() {
    final unsaved = Store.unsaved;
    setState(() {
      _lobby = Store.loadLobby();
      _prompted = unsaved;
      _screen = unsaved != null ? _Screen.replacing : _Screen.setup;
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
    Widget body;
    switch (_screen) {
      case _Screen.title:
        body = PopScope(
          canPop: !_rules,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _closeRules();
          },
          child: Stack(
            children: [
              ExcludeFocus(
                excluding: _rules,
                child: TitleScreen(
                  games: Store.games(),
                  onOpen: _open,
                  onGames: () => setState(() => _screen = _Screen.games),
                  onNew: _new,
                  onRules: () => setState(() => _rules = true),
                  onJoin: () => setState(() => _screen = _Screen.join),
                  rulesFocus: _rulesButton,
                ),
              ),
              if (_rules) RulesView(onClose: _closeRules),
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
      case _Screen.leaving:
        final g = _prompted!;
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _promptKey.currentState?.back() != true) _open(g);
          },
          child: SavePrompt(
            key: _promptKey,
            game: g,
            title: 'Save this game?',
            onSave: (name) {
              Store.nameGame(g.id, name);
              _title();
            },
            otherLabel: 'Leave without saving',
            onOther: _title,
            backLabel: 'Keep playing',
            onBack: () => _open(g),
          ),
        );
      case _Screen.replacing:
        final g = _prompted!;
        body = PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _promptKey.currentState?.back() != true) _title();
          },
          child: SavePrompt(
            key: _promptKey,
            game: g,
            title: 'Save the game in progress first?',
            onSave: (name) {
              Store.nameGame(g.id, name);
              setState(() => _screen = _Screen.setup);
            },
            otherLabel: 'Discard it',
            confirmOther: 'Discard this game? It cannot be brought back.',
            onOther: () {
              Store.deleteGame(g.id);
              setState(() => _screen = _Screen.setup);
            },
            backLabel: 'Back',
            onBack: _title,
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
