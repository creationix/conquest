// The game's sound: WAVs for the remote, for events and for music, and a WAV
// loop of wind and sea under the map. All made by tool/sounds.dart. No AAC:
// some TVs decode it on a DSP that fails and silences the whole TV. A web page
// plays the same sounds as AAC instead, through platform.dart.
//
// Sound is Off / Soft / Full (Soft to start) and the ambience On / Off. The
// rules for not being annoying live here: the cursor tick is rate-limited and
// varies in pitch, focus sounds play only when a person moved the focus, no
// more than a few long sounds at once, the computer's moves are quieter than
// people's, and the ambience dips under big moments and stops in the background.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/platform.dart';

enum SoundLevel { off, soft, full }

const soundLevelNames = {SoundLevel.off: 'Off', SoundLevel.soft: 'Soft', SoundLevel.full: 'Full'};

class Sound with WidgetsBindingObserver {
  Sound._();
  static final _i = Sound._();

  static SoundLevel level = SoundLevel.soft;
  static bool ambience = true;

  /// The musical moments (a march for a won battle, Bach when the game is won).
  static bool music = true;
  static SharedPreferences? _prefs;
  static bool _enabled = false;

  static const _instant = {'tick0': 4, 'tick1': 4, 'tick2': 4, 'focus': 3, 'select': 2, 'back': 2, 'error': 2};
  static final _pools = <String, AudioPool>{};
  static final _playing = <Voice>[];
  static Voice? _loop;
  static bool _loopWanted = false, _foreground = true;
  static double _duck = 1;
  static Timer? _unduck;
  static DateTime _lastTick = DateTime(0), _lastKey = DateTime(0);
  static int _tickVariant = 0;

  static double get _master => const {SoundLevel.off: 0.0, SoundLevel.soft: 0.5, SoundLevel.full: 1.0}[level]!;

  static Future<void> init() async {
    // Widget tests have no audio.
    if (!kIsWeb && (Platform.environment.containsKey('FLUTTER_TEST') || !(Platform.isAndroid || Platform.isMacOS))) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      level = SoundLevel.values.asNameMap()[_prefs!.getString('sound')] ?? SoundLevel.soft;
      ambience = _prefs!.getBool('ambience') ?? true;
      music = _prefs!.getBool('music') ?? true;
      if (kIsWeb) {
        final assets = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets();
        final names = [
          for (final a in assets)
            if (a.startsWith('assets/sounds/')) a.split('/').last.replaceFirst('.wav', ''),
        ];
        // The wind and sea start once they've loaded.
        PageSound.init(names).then((_) => _syncLoop());
      } else {
        await AudioPlayer.global.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
        for (final e in _instant.entries) {
          _pools[e.key] = await AudioPool.create(source: AssetSource('sounds/${e.key}.wav'), maxPlayers: e.value);
        }
      }
      _enabled = true;
      WidgetsBinding.instance.addObserver(_i);
      HardwareKeyboard.instance.addHandler(_onKey);
    } catch (e) {
      debugPrint('sound unavailable: $e');
    }
  }

  static void setLevel(SoundLevel l) {
    level = l;
    _prefs?.setString('sound', l.name);
    _syncLoop();
    play('select');
  }

  static void setAmbience(bool on) {
    ambience = on;
    _prefs?.setBool('ambience', on);
    _syncLoop();
  }

  /// Starts a sound: on a page through Web Audio, in the apps through audioplayers.
  static Voice? _start(String name, double volume, {bool loop = false}) => kIsWeb ? PageSound.play(name, volume, loop: loop) : _PlayerVoice(name, volume, loop);

  static void setMusic(bool on) {
    music = on;
    _prefs?.setBool('music', on);
    if (!on) stopMusic();
  }

  static Voice? _song;
  static Timer? _songTimer;

  /// Plays a piece of music, replacing any piece already playing. The wind
  /// and sea step back for as long as it lasts. `force` plays it even with
  /// music turned off (the sound test).
  static void playMusic(String name, {double gain = 1, double delayMs = 0, bool force = false}) {
    if (!_enabled || level == SoundLevel.off || !_foreground || !(music || force)) return;
    if (delayMs > 0) {
      _songTimer?.cancel();
      _songTimer = Timer(Duration(milliseconds: delayMs.round()), () => playMusic(name, gain: gain, force: force));
      return;
    }
    stopMusic();
    final p = _song = _start(name, (gain * _master).clamp(0.0, 1.0));
    if (p == null) return;
    _duck = 0.2;
    _unduck?.cancel();
    _loop?.setVolume(_loopVolume);
    p.done.then((_) {
      if (_song != p) return;
      _song = null;
      _undip();
    });
  }

  static void stopMusic() {
    _songTimer?.cancel();
    final p = _song;
    _song = null;
    if (p != null) {
      p.stop();
      _undip();
    }
  }

  /// The game screen wants the wind and sea while it is up.
  static void gameOpen(bool open) {
    _loopWanted = open;
    if (!open) stopMusic();
    _syncLoop();
  }

  /// Notes which keys people press, so focus moves they caused make a sound
  /// and ones the game made by itself stay quiet. Back sounds here too.
  static bool _onKey(KeyEvent e) {
    if (e is KeyDownEvent) {
      _lastKey = DateTime.now();
      final k = e.logicalKey;
      if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.gameButtonB) {
        play('back');
      }
    }
    return false;
  }

  static bool get _personMoved => DateTime.now().difference(_lastKey).inMilliseconds < 250;

  /// The cursor moved over the map.
  static void tick() {
    final now = DateTime.now();
    if (now.difference(_lastTick).inMilliseconds < 55) return;
    _lastTick = now;
    _tickVariant = (_tickVariant + 1 + math.Random().nextInt(2)) % 3;
    play('tick$_tickVariant', gain: 0.8);
  }

  static DateTime _lastFate = DateTime(0);
  static bool _fateLow = false;

  /// A computer lord makes a move on the map: da-da-da-DUM, alternating
  /// G-G-G-E♭ and F-F-F-D as in the symphony, never two on top of each other.
  static void fate({bool force = false}) {
    if (!(music || force)) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastFate).inMilliseconds < 1200) return;
    _lastFate = now;
    play(_fateLow ? 'fate2' : 'fate', gain: 0.75);
    _fateLow = !_fateLow;
  }

  /// A person won a battle: a few bars of a march, chosen at random.
  static void battleWon({double delayMs = 0}) {
    const pieces = ['anchors', 'marseillaise', 'victory'];
    playMusic(pieces[math.Random().nextInt(pieces.length)], gain: 0.85, delayMs: delayMs);
  }

  /// A button or setting gained focus.
  static void focus({bool force = false}) {
    if (force || _personMoved) play('focus');
  }

  /// Plays a sound by name, `delayMs` from now. `gain` is 0..1 before the level.
  static void play(String name, {double gain = 1, double delayMs = 0, bool duck = false}) {
    if (!_enabled || level == SoundLevel.off || !_foreground) return;
    if (delayMs > 0) {
      Timer(Duration(milliseconds: delayMs.round()), () => play(name, gain: gain, duck: duck));
      return;
    }
    final v = (gain * _master).clamp(0.0, 1.0);
    final pool = _pools[name];
    if (pool != null) {
      pool.start(volume: v);
      return;
    }
    if (kIsWeb && _instant.containsKey(name)) {
      PageSound.play(name, v); // short, and cheap in Web Audio: no limit
      return;
    }
    if (_playing.length >= 4) _playing.removeAt(0).stop();
    if (duck) _dip();
    final p = _start(name, v);
    if (p == null) return;
    _playing.add(p);
    p.done.then((_) => _playing.remove(p));
  }

  /// Lowers the wind and sea for a big moment, then brings them back slowly.
  static void _dip() {
    if (_song != null) return; // already low under the music
    _duck = 0.35;
    _loop?.setVolume(_loopVolume);
    _undip(hold: 12);
  }

  static void _undip({int hold = 0}) {
    _unduck?.cancel();
    var steps = 0;
    _unduck = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (++steps < hold) return; // hold under the sound
      _duck = math.min(1, _duck + 0.05);
      _loop?.setVolume(_loopVolume);
      if (_duck >= 1) t.cancel();
    });
  }

  static double get _loopVolume => 0.55 * _master * _duck;

  static Future<void> _syncLoop() async {
    if (!_enabled) return;
    final on = _loopWanted && ambience && level != SoundLevel.off && _foreground;
    if (on) {
      if (_loop == null) {
        final p = _loop = _start('ambience', 0, loop: true);
        // Fade in over two seconds rather than starting at full.
        for (var i = 1; i <= 10 && p != null && _loop == p; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          p.setVolume(_loopVolume * i / 10);
        }
      } else {
        _loop!.setVolume(_loopVolume);
      }
    } else if (_loop != null) {
      final p = _loop!;
      _loop = null;
      p.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) stopMusic();
    _syncLoop();
  }
}

/// A sound through audioplayers, with a player that doesn't ask for its
/// position every frame: by default each playing sound does, through
/// Android's main thread, which made a busy TV stutter.
class _PlayerVoice implements Voice {
  final _p = AudioPlayer()..positionUpdater = null;
  final _done = Completer<void>();

  _PlayerVoice(String name, double volume, bool loop) {
    _p.onPlayerComplete.first.then((_) => _end(), onError: (Object _) {});
    () async {
      if (loop) await _p.setReleaseMode(ReleaseMode.loop);
      await _p.play(AssetSource('sounds/$name.wav'), volume: volume);
    }().catchError((Object _) => _end());
  }

  void _end() {
    if (_done.isCompleted) return;
    _done.complete();
    _p.dispose();
  }

  @override
  void setVolume(double v) => _p.setVolume(v);

  @override
  void stop() {
    if (_done.isCompleted) return;
    _done.complete();
    _p.stop().then((_) => _p.dispose());
  }

  @override
  Future<void> get done => _done.future;
}
