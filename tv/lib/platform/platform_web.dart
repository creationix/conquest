// The web page's side of platform.dart. It must run on Safari 15.8 (an iPad mini 4).

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// The rooms of the address the page came from, which every address of the
/// project shares; from a copy served on this computer, the game's own.
final Uri roomUrl = () {
  final here = Uri.base;
  if (here.host == 'localhost' || here.host == '127.0.0.1') return Uri.parse('wss://conquest.creationix.com/_revision/room');
  return Uri(scheme: here.scheme == 'http' ? 'ws' : 'wss', host: here.host, port: here.hasPort ? here.port : null, path: '/_revision/room');
}();

/// The page's own address, which keeps the game's feedback; from a copy
/// served on this computer, the game's.
final Uri revisionOrigin = () {
  final here = Uri.base;
  if (here.host == 'localhost' || here.host == '127.0.0.1') return Uri.parse('https://conquest.creationix.com');
  return Uri(scheme: here.scheme, host: here.host, port: here.hasPort ? here.port : null);
}();

/// How revision counts what the page sends.
const revisionChannel = 'web';

/// The free web page may send a middling rating at the end of a game with
/// one tap. A store build of the apps never does: see platform_io.dart.
const sendsOnOneTap = true;

/// A WebSocket that sends and receives text.
class Socket {
  final web.WebSocket _ws;
  final _in = StreamController<String>();
  int? closeCode;

  Socket._(this._ws) {
    _ws.onmessage = (web.MessageEvent e) {
      final data = e.data;
      if (data.isA<JSString>()) _in.add((data as JSString).toDart);
    }.toJS;
    _ws.onclose = (web.CloseEvent e) {
      closeCode = e.code;
      _in.close();
    }.toJS;
  }

  static Future<Socket> connect(Uri url) {
    final ws = web.WebSocket(url.toString());
    final open = Completer<Socket>();
    ws.onopen = (web.Event _) {
      if (!open.isCompleted) open.complete(Socket._(ws));
    }.toJS;
    ws.onclose = (web.Event _) {
      if (!open.isCompleted) open.completeError(StateError('closed'));
    }.toJS;
    return open.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        ws.close();
        throw TimeoutException('connect');
      },
    );
  }

  /// Every text message, ending when the connection closes.
  Stream<String> get messages => _in.stream;
  void send(String text) => _ws.send(text.toJS);
  Future<void> close() async => _ws.close();
}

/// The body of a GET, or null if it fails or takes more than 4 seconds.
Future<String?> fetchText(Uri url) async {
  try {
    final res = await web.window.fetch(url.toString().toJS).toDart.timeout(const Duration(seconds: 4));
    if (!res.ok) return null;
    return (await res.text().toDart.timeout(const Duration(seconds: 4))).toDart;
  } on Object {
    return null;
  }
}

/// POSTs [body] as JSON, with the page's cookies if it's the page's own
/// address: the status and the answer's JSON (null if it isn't any), or
/// null if it fails or takes more than 8 seconds. Never throws.
Future<(int, Object?)?> postJson(Uri url, Object body) async {
  try {
    final headers = web.Headers()..append('content-type', 'application/json');
    final init = web.RequestInit(method: 'POST', headers: headers, body: jsonEncode(body).toJS, credentials: 'same-origin');
    final res = await web.window.fetch(url.toString().toJS, init).toDart.timeout(const Duration(seconds: 8));
    final text = (await res.text().toDart.timeout(const Duration(seconds: 8))).toDart;
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      // Not JSON: the status says enough.
    }
    return (res.status, json);
  } on Object {
    return null;
  }
}

/// One sound playing.
abstract class Voice {
  void setVolume(double v);
  void stop();
  Future<void> get done;
}

class _BufferVoice implements Voice {
  final web.AudioBufferSourceNode _src;
  final web.GainNode _gain;
  final _done = Completer<void>();
  _BufferVoice(this._src, this._gain) {
    _src.onended = (web.Event _) {
      if (!_done.isCompleted) _done.complete();
    }.toJS;
  }

  @override
  void setVolume(double v) => _gain.gain.value = v;

  @override
  void stop() {
    try {
      _src.stop();
    } on Object {
      // already stopped
    }
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

web.AudioContext? _ctx;
final _buffers = <String, web.AudioBuffer>{};
var _names = const <String>[];
Completer<void>? _loaded;

/// The game's sounds through Web Audio, from `sounds/<name>.m4a` beside the
/// page (AAC: a tenth the size of the apps' WAVs). A browser lets a page make
/// sound only after a touch or a key, so nothing loads until then.
abstract final class PageSound {
  /// Resolves once every sound is loaded, after the first touch or key.
  static Future<void> init(List<String> names) {
    _names = names;
    final loaded = _loaded = Completer<void>();
    final unlock = (web.Event _) {
      _start();
    }.toJS;
    for (final type in ['pointerdown', 'touchend', 'click', 'keydown']) {
      web.window.addEventListener(type, unlock, true.toJS);
    }
    web.document.addEventListener(
      'visibilitychange',
      (web.Event _) {
        final ctx = _ctx;
        if (ctx != null) web.document.hidden ? ctx.suspend() : ctx.resume();
      }.toJS,
    );
    return loaded.future;
  }

  static void _start() {
    var ctx = _ctx;
    if (ctx == null) {
      ctx = _ctx = web.AudioContext();
      // Older iOS needs a sound started inside the first gesture.
      try {
        final src = ctx.createBufferSource()..buffer = ctx.createBuffer(1, 1, 22050);
        src.connect(ctx.destination);
        src.start();
      } on Object {
        // not needed here
      }
      _loadAll(ctx);
    }
    if (!web.document.hidden && ctx.state != 'running') ctx.resume();
  }

  static Future<void> _loadAll(web.AudioContext ctx) async {
    await Future.wait([
      for (final name in _names)
        () async {
          try {
            final res = await web.window.fetch('sounds/$name.m4a'.toJS).toDart;
            final data = await res.arrayBuffer().toDart;
            _buffers[name] = await ctx.decodeAudioData(data).toDart;
          } on Object {
            // That one stays silent.
          }
        }(),
    ]);
    _loaded?.complete();
  }

  static Voice? play(String name, double volume, {bool loop = false}) {
    final ctx = _ctx, buffer = _buffers[name];
    if (ctx == null || buffer == null || ctx.state != 'running') return null;
    final gain = ctx.createGain();
    gain.gain.value = volume;
    gain.connect(ctx.destination);
    final src = ctx.createBufferSource()
      ..buffer = buffer
      ..loop = loop;
    src.connect(gain);
    final voice = _BufferVoice(src, gain);
    src.start();
    return voice;
  }
}

/// Tells the page (index.html) whether the game is idle, on its title
/// screen, so a new version reloads then and never in the middle of a game.
void setIdle(bool idle) {
  final f = globalContext.getProperty<JSAny?>('conquestIdle'.toJS);
  if (f.isA<JSFunction>()) (f as JSFunction).callAsFunction(null, idle.toJS);
}

String? _meta(String name) => web.document.querySelector('meta[name="$name"]')?.getAttribute('content');

/// Revision supplies the release tag on deploys, or a preview version.
String get releaseLabel {
  final tag = _meta('release');
  return tag == null || tag == 'dev' ? _meta('version') ?? 'dev' : tag;
}

/// The version revision serves, which names its commit, sent with a finished game.
String get buildLabel => _meta('version') ?? 'dev';

/// The player's choice about sharing finished games, where revision's own
/// /_revision/sharing.js keeps it: true, false, or null if there is none.
bool? pageSharing() {
  try {
    final kept = web.window.localStorage.getItem('revision:sharing');
    return kept == null ? null : kept == 'on';
  } on Object {
    // Storage that can't be read can't say they agreed.
    return false;
  }
}

void keepPageSharing(bool on) {
  try {
    web.window.localStorage.setItem('revision:sharing', on ? 'on' : 'off');
  } on Object {
    // Not kept: it stays as it was.
  }
}

/// Saves from the retired TypeScript client live outside Flutter preferences.
String? legacyValue(String key) => web.window.localStorage.getItem(key);
