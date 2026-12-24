// Title and new-game screens: every setting is a spinner (left and right),
// with a live preview of the map these settings give.

import 'package:flutter/widgets.dart' hide Action;

import '../engine/rules.dart';
import '../engine/types.dart';
import 'harbor.dart';
import 'map_view.dart';
import 'privacy.dart';
import 'saves_screen.dart';
import 'store.dart';
import 'widgets.dart';

const skillNames = {1: 'Casual', 2: 'Strategic', 3: 'Expert'};
const levelNames = {1: 'Beginner', 2: 'Intermediate', 3: 'Advanced', 4: 'Expert'};
const levelHelp = {
  1: 'Start with gold and horses. No trading.',
  2: 'Add iron, coal, timber and trade.',
  3: 'Build boats to cross the seas.',
  4: 'Move units during Shipment.',
};

/// The rules a game was set up with, as label and value, worded as on the setup screen.
List<(String, String)> settingsRows(Settings s) => [
  ('Level', levelNames[s.level]!),
  s.domination ? ('Victory', 'Domination') : ('Cities to win', '${s.citiesToWin}'),
  ('Chance', const {'low': 'Low', 'medium': 'Medium', 'high': 'High'}[s.chance]!),
  ('Resources', const {'low': 'Scarce', 'medium': 'Normal', 'high': 'Plentiful'}[s.abundance]!),
  ('Lands', s.selection == 'pick' ? 'Take turns' : 'Deal'),
  (
    'World',
    s.map.kind == 'classic'
        ? 'Classic'
        : '${const {'small': 'Small', 'medium': 'Medium', 'large': 'Large'}[s.map.size]}, ${const {'low': 'little', 'medium': 'some', 'high': 'lots of'}[s.map.water]} water',
  ),
];

class TitleScreen extends StatelessWidget {
  /// Saved games, most recently played first.
  final List<SavedGame> games;
  final void Function(SavedGame) onOpen;
  final VoidCallback onGames, onNew, onRules, onJoin;
  final FocusNode? rulesFocus;
  final VoidCallback? onFeedback;
  final FocusNode? feedbackFocus;

  /// The code of the online game this device was in when the app closed,
  /// and why it couldn't go back in, if it tried.
  final String? online, onlineNote;
  final VoidCallback? onRejoin;
  const TitleScreen({
    super.key,
    required this.games,
    required this.onOpen,
    required this.onGames,
    required this.onNew,
    required this.onRules,
    required this.onJoin,
    this.rulesFocus,
    this.onFeedback,
    this.feedbackFocus,
    this.online,
    this.onlineNote,
    this.onRejoin,
  });

  @override
  Widget build(BuildContext context) {
    final latest = games.firstOrNull;
    final portrait = isPortrait(context);
    // The padding leaves room for a focused button to grow and glow: the
    // scroll view clips what it holds to its own bounds.
    final menu = SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: SizedBox(
        width: fitWidth(context, portrait ? 460 : 400, margin: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Conquest',
              textAlign: TextAlign.center,
              // Set like the homepage's title.
              style: TextStyle(
                fontFamily: 'Gelasio',
                fontSize: 60,
                height: 1.1,
                fontWeight: FontWeight.w500,
                color: textColor,
                letterSpacing: -2.4,
                shadows: [Shadow(color: Color(0x5500171d), offset: Offset(0, 3), blurRadius: 12)],
              ),
            ),
            const Text('Turn-based strategy for the whole family', textAlign: TextAlign.center, style: tMuted),
            SizedBox(height: portrait ? 22 : 24),
            if (online != null) ...[
              TvButton(
                'Back to online game $online',
                sub: onlineNote ?? 'The game this device was in',
                icon: 'person',
                primary: true,
                autofocus: true,
                onPressed: onRejoin,
              ),
              const SizedBox(height: 12),
            ],
            if (latest != null) ...[
              TvButton(
                'Continue "${latest.name}"',
                sub: describeGame(latest),
                dots: humanDots(latest),
                primary: online == null,
                autofocus: online == null,
                onPressed: () => onOpen(latest),
              ),
              const SizedBox(height: 12),
            ],
            if (games.isNotEmpty) ...[TvButton('Saved games (${games.length})', onPressed: onGames), const SizedBox(height: 12)],
            TvButton(
              'New game',
              icon: portrait ? 'city' : null,
              primary: latest == null && online == null,
              autofocus: latest == null && online == null,
              onPressed: onNew,
            ),
            const SizedBox(height: 12),
            TvButton('Join a game', icon: portrait ? 'person' : null, sub: 'Hosted on another device', onPressed: onJoin),
            const SizedBox(height: 12),
            TvButton('How to play', icon: portrait ? 'star' : null, focusNode: rulesFocus, onPressed: onRules),
            if (onFeedback != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TvButton('Feedback', focusNode: feedbackFocus, onPressed: onFeedback)),
                  const SizedBox(width: 12),
                  Expanded(child: TvButton('Privacy', onPressed: () => openPrivacy(context))),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    // In landscape the illustration fills the screen, darkened on the left
    // behind the menu and clear on the right, where the castle stands.
    if (!portrait) {
      return Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [Color(0xeb091d27), Color(0xc7091d27), Color(0x1a091d27)], stops: [0, .5, .8]),
                ),
                child: Harbor(alignment: Alignment(.8, 0)),
              ),
            ),
          ),
          Align(alignment: const Alignment(-.7, 0), child: menu),
        ],
      );
    }

    // Let the illustration yield space to saves and rejoin prompts on short phones.
    final height = MediaQuery.sizeOf(context).height;
    final reserve = 324 + (onFeedback == null ? 0 : 60) + (latest == null ? 0 : 80) + (games.length > 1 ? 60 : 0) + (online == null ? 0 : 80);
    final top = (height - reserve).clamp(0.0, height * .48);
    return ColoredBox(
      color: bg,
      child: Stack(
        children: [
          if (top > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 38,
              child: const RepaintBoundary(
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00091d27), bg], stops: [.58, 1]),
                  ),
                  child: Harbor(alignment: Alignment(.8, -.6)),
                ),
              ),
            ),
          Positioned.fill(
            top: top,
            child: Center(child: menu),
          ),
        ],
      ),
    );
  }
}

class SetupScreen extends StatefulWidget {
  final Lobby lobby;
  final void Function(Lobby) onStart;
  final VoidCallback onBack;
  const SetupScreen({super.key, required this.lobby, required this.onStart, required this.onBack});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late Lobby lobby = widget.lobby;
  // Keep the seat when switched off so cycling through roles keeps its skill.
  late final _seats = [for (var i = 0; i < lobby.slots.length; i++) lobby.slots[i] ?? PlayerSetup(colors[i].name, i, false, personality: Personality.builder)];
  String _previewKey = '';
  GameState? _preview;
  final _sharing = GlobalKey();

  Settings get s => lobby.settings;

  void _change(void Function() f) {
    setState(f);
    // The classic map has islands, so it needs boats.
    if (s.map.kind == 'classic' && s.level < 3) s.level = 3;
    Store.saveLobby(lobby);
  }

  GameState _previewState() {
    final key = '${s.seed}:${s.level}:${s.map.kind}:${s.map.size}:${s.map.water}:${s.abundance}';
    if (key != _previewKey || _preview == null) {
      _previewKey = key;
      final (map, sites) = previewMap(s);
      _preview = GameState(
        settings: s.copy(),
        map: map,
        seed: 0,
        players: [],
        territories: [for (final site in sites) TerritoryState(site: site)],
        order: [],
      );
    }
    return _preview!;
  }

  @override
  Widget build(BuildContext context) {
    final players = lobby.players;
    final humans = players.where((p) => !p.ai).length;
    final canStart = players.length >= 2;
    final previewState = _previewState();
    final sites = previewState.territories.where((t) => t.site != null).length;
    final mapValue = s.map.kind == 'classic' ? 'classic' : s.map.size;
    // Keep both exits within reach when scrolling through a long touch setup.
    // A remote uses the original single list so Up/Down never skips a row.
    final pinned = !InputMode.keyboard.value;
    final start = TvButton(
      canStart ? 'Start the game' : 'Choose at least two lords',
      primary: true,
      autofocus: true,
      onPressed: canStart ? () => widget.onStart(lobby) : null,
    );
    final back = TvButton('Back', expand: !pinned, onPressed: widget.onBack);
    final settings = FocusTraversalGroup(
      // Inner padding leaves room for the focused row's ring, which grows a little.
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'New game',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: textColor),
            ),
            if (!pinned) ...[const SizedBox(height: 12), start],
            // Said where it happens, with the way to the switch: a tap, or down the list.
            if (Store.sharing) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => Scrollable.ensureVisible(_sharing.currentContext!, alignment: 0.5, duration: const Duration(milliseconds: 250)),
                child: const Text('Finished games are shared with Tim, to make the game better. Turn it off under Sharing, below.', style: tSmall),
              ),
            ],
            const SizedBox(height: 16),
            const Text('LORDS', style: TextStyle(fontSize: 12.5, color: muted, letterSpacing: 1)),
            const SizedBox(height: 6),
            for (var i = 0; i < lobby.slots.length; i++) ...[
              TvSpinner<String>(
                key: ValueKey('seat-$i'),
                label: colors[i].name,
                dot: lordFill(i),
                values: const ['person', 'computer', 'off'],
                value: lobby.slots[i] == null ? 'off' : (lobby.slots[i]!.ai ? 'computer' : 'person'),
                show: (v) => const {'person': 'Person', 'computer': 'Computer', 'off': '—'}[v]!,
                onChanged: (v) => _change(() {
                  _seats[i].ai = v == 'computer';
                  lobby.slots[i] = v == 'off' ? null : _seats[i];
                }),
              ),
              if (lobby.slots[i]?.ai == true) ...[
                const SizedBox(height: 2),
                TvSpinner<int>(
                  key: ValueKey('skill-$i'),
                  label: '${colors[i].name} skill',
                  dot: lordFill(i),
                  values: const [1, 2, 3],
                  value: _seats[i].aiDepth,
                  show: (depth) => skillNames[depth]!,
                  onChanged: (depth) => _change(() => _seats[i].aiDepth = depth),
                ),
                if (s.domination) ...[
                  const SizedBox(height: 2),
                  TvSpinner<Personality>(
                    key: ValueKey('style-$i'),
                    label: '${colors[i].name} style',
                    dot: lordFill(i),
                    values: Personality.values,
                    value: _seats[i].personality,
                    show: (v) => switch (v) {
                      Personality.balanced => 'Balanced',
                      Personality.builder => 'Builder',
                      Personality.rival => 'Rival',
                    },
                    help: switch (_seats[i].personality) {
                      Personality.balanced => 'Grows cities first, then saves for shots.',
                      Personality.builder => 'Keeps building cities before spending on shots.',
                      Personality.rival => 'Fires early and favors rival catapults.',
                    },
                    onChanged: (v) => _change(() => _seats[i].personality = v),
                  ),
                ],
              ],
              const SizedBox(height: 6),
            ],
            Text(
              humans == 0
                  ? 'All lords are computers. Choose Person to play.'
                  : humans > 1
                  ? 'Take turns on this device.'
                  : 'Computer lords fill the other seats.',
              style: humans == 0 ? tSmall.copyWith(color: accent) : tSmall,
            ),
            const SizedBox(height: 16),
            const Text('RULES', style: TextStyle(fontSize: 12.5, color: muted, letterSpacing: 1)),
            const SizedBox(height: 6),
            TvSpinner<int>(
              label: 'Level',
              values: const [1, 2, 3, 4],
              value: s.level,
              help: levelHelp[s.level],
              show: (v) => levelNames[v]!,
              onChanged: (v) => _change(() {
                s.level = v;
                if (v < 3 && s.map.kind == 'classic') s.map.kind = 'random';
              }),
            ),
            const SizedBox(height: 6),
            TvSpinner<String>(
              label: 'Chance',
              values: const ['low', 'medium', 'high'],
              value: s.chance,
              help: const {'low': 'Attackers win ties.', 'medium': 'A coin toss breaks ties.', 'high': 'Long shots can win.'}[s.chance],
              show: (v) => const {'low': 'Low', 'medium': 'Medium', 'high': 'High'}[v]!,
              onChanged: (v) => _change(() => s.chance = v),
            ),
            const SizedBox(height: 6),
            TvSpinner<int>(
              label: 'Victory',
              values: const [3, 4, 5, 6, 0],
              value: s.citiesToWin,
              show: (v) => v == 0 ? 'Domination' : '$v cities',
              help: s.domination ? 'Last lord standing. Pick a style for each computer above.' : 'Reach the goal and lead at year’s end.',
              onChanged: (v) => _change(() => s.citiesToWin = v),
            ),
            const SizedBox(height: 6),
            TvSpinner<String>(
              label: 'Resources',
              values: const ['low', 'medium', 'high'],
              value: s.abundance,
              help: '$sites of ${previewState.territories.length} lands have resources.',
              show: (v) => const {'low': 'Scarce', 'medium': 'Normal', 'high': 'Plentiful'}[v]!,
              onChanged: (v) => _change(() => s.abundance = v),
            ),
            const SizedBox(height: 6),
            TvSpinner<String>(
              label: 'Lands',
              values: const ['pick', 'deal'],
              value: s.selection,
              help: s.selection == 'pick' ? 'Choose one land at a time.' : 'Deal lands evenly at random.',
              show: (v) => v == 'pick' ? 'Take turns' : 'Deal',
              onChanged: (v) => _change(() => s.selection = v),
            ),
            const SizedBox(height: 16),
            const Text('MAP', style: TextStyle(fontSize: 12.5, color: muted, letterSpacing: 1)),
            const SizedBox(height: 6),
            TvSpinner<String>(
              label: 'World',
              values: const ['small', 'medium', 'large', 'classic'],
              value: mapValue,
              help: mapValue == 'classic' ? 'Needs boats (Advanced or Expert).' : null,
              show: (v) => const {'small': 'Small', 'medium': 'Medium', 'large': 'Large', 'classic': 'Classic'}[v]!,
              onChanged: (v) => _change(() {
                if (v == 'classic') {
                  s.map.kind = 'classic';
                } else {
                  s.map.kind = 'random';
                  s.map.size = v;
                }
              }),
            ),
            const SizedBox(height: 6),
            if (s.map.kind == 'random') ...[
              TvSpinner<String>(
                label: 'Water',
                values: const ['low', 'medium', 'high'],
                value: s.map.water,
                show: (v) => const {'low': 'Little', 'medium': 'Some', 'high': 'Lots'}[v]!,
                onChanged: (v) => _change(() => s.map.water = v),
              ),
              const SizedBox(height: 6),
              TvButton('Draw another map', onPressed: () => _change(() => s.seed = randomSeed())),
              const SizedBox(height: 6),
            ],
            const SizedBox(height: 10),
            const Text('SOUND', style: TextStyle(fontSize: 12.5, color: muted, letterSpacing: 1)),
            const SizedBox(height: 6),
            const SoundSettings(),
            const SizedBox(height: 6),
            const MusicSettings(),
            const SizedBox(height: 6),
            const SpeedSettings(),
            if (desktop) ...[const SizedBox(height: 6), const HoverSettings()],
            const SizedBox(height: 16),
            const Text('SHARING', style: TextStyle(fontSize: 12.5, color: muted, letterSpacing: 1)),
            const SizedBox(height: 6),
            SharingSettings(key: _sharing, onChanged: () => setState(() {})),
            if (!pinned) ...[const SizedBox(height: 10), back],
          ],
        ),
      ),
    );
    final controls = pinned
        ? Column(
            children: [
              Expanded(child: settings),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: line)),
                ),
                child: Row(
                  children: [
                    back,
                    const SizedBox(width: 10),
                    Expanded(child: start),
                  ],
                ),
              ),
            ],
          )
        : settings;
    final preview = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: MapView(state: previewState, interactive: false)),
        const SizedBox(height: 8),
        Text(
          'Map ${s.seed} · ${previewState.territories.length} lands · ${levelNames[s.level]} · ${s.domination ? 'Domination' : '${s.citiesToWin} cities to win'}',
          textAlign: TextAlign.center,
          style: tMuted,
        ),
      ],
    );
    if (isPortrait(context)) {
      // Held upright: the map's preview above the settings.
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: (MediaQuery.sizeOf(context).height * .3).clamp(128, 300), child: preview),
            const SizedBox(height: 4),
            Expanded(child: controls),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 36, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 424, child: controls),
          const SizedBox(width: 28),
          Expanded(child: preview),
        ],
      ),
    );
  }
}

/// Compass ticks and gilded rules around the castle.
