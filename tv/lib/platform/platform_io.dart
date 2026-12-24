// The apps' side of platform.dart.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kDebugMode;
import 'package:flutter/services.dart' show MethodChannel;

/// The version and build number, which Flutter passes to every build: from
/// pubspec.yaml, or the build number CI gives.
const _version = String.fromEnvironment('FLUTTER_BUILD_NAME');
const _build = String.fromEnvironment('FLUTTER_BUILD_NUMBER');
const releaseLabel = 'v$_version · Build $_build';

/// The game's own address on revision, which keeps its players' feedback.
final revisionOrigin = Uri.parse('https://conquest.creationix.com');

/// Where this copy came from, which decides whether it asks to share finished
/// games and labels what's sent: 'test' only once a check proves this is a
/// test build, and 'store' for any other, or in any doubt. On iOS native code
/// answers (AppDelegate.swift). Android can't say: Google Play installs
/// testers' and players' copies alike, and anyone can install the APKs from
/// GitHub. So there the app asks the game's site which builds are in testing.
/// The arguments are for tests.
Future<String> installChannel({
  bool debug = kDebugMode,
  TargetPlatform? platform,
  String build = _build,
  Future<String?> Function(Uri url) get = fetchText,
}) async {
  // A debug build is a developer's own.
  if (debug) return 'test';
  try {
    switch (platform ?? defaultTargetPlatform) {
      case TargetPlatform.android:
        final list = jsonDecode(await get(revisionOrigin.resolve('/testing.json')) ?? '{}') as Map;
        return (list['builds'] as List).contains(int.parse(build)) ? 'test' : 'store';
      case TargetPlatform.iOS:
        final answer = await const MethodChannel('conquest/install').invokeMethod<String>('channel').timeout(const Duration(seconds: 10));
        return answer == 'test' ? 'test' : 'store';
      default:
        return 'store'; // the Mac app has no store to ask yet
    }
  } on Object {
    return 'store';
  }
}

/// A rating at the end of a game only opens the card that shows what would be
/// sent, for its Send button. The web page sends a middling one with one tap.
const sendsOnOneTap = false;

/// The game server's rooms, shared by every address of the project.
final roomUrl = Uri.parse('wss://conquest.creationix.com/_revision/room');

/// A WebSocket that sends and receives text.
class Socket {
  final WebSocket _ws;
  Socket._(this._ws);

  static Future<Socket> connect(Uri url) async {
    final ws = await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 10));
    // Pings find a connection that died quietly (a TV's Wi-Fi), and keep it open.
    ws.pingInterval = const Duration(seconds: 15);
    return Socket._(ws);
  }

  /// Every text message, ending when the connection closes.
  late final Stream<String> messages = _ws.where((m) => m is String).cast<String>();
  int? get closeCode => _ws.closeCode;
  void send(String text) => _ws.add(text);
  Future<void> close() => _ws.close();
}

/// The body of a GET, or null if it fails or takes more than 4 seconds.
Future<String?> fetchText(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await client.getUrl(url);
    final res = await req.close().timeout(const Duration(seconds: 4));
    return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 4));
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// POSTs [body] as JSON: the status and the answer's JSON (null if it isn't
/// any), or null if it fails or takes more than 8 seconds. Never throws.
Future<(int, Object?)?> postJson(Uri url, Object body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.postUrl(url).timeout(const Duration(seconds: 8));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 8));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      // Not JSON: the status says enough.
    }
    return (res.statusCode, json);
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// One sound playing.
abstract class Voice {
  void setVolume(double v);
  void stop();
  Future<void> get done;
}

/// The page's sound: the apps play through audioplayers instead.
abstract final class PageSound {
  static Future<void> init(List<String> names) async {}
  static Voice? play(String name, double volume, {bool loop = false}) => null;
}

/// The page may reload to a new version while [idle]: only a page has versions.
void setIdle(bool idle) {}

String? legacyValue(String key) => null;

/// Only the page keeps the sharing choice in the page's own storage: the
/// apps keep it with their other settings.
bool? pageSharing() => null;
void keepPageSharing(bool on) {}

/// Which build this is, sent with a finished game.
const buildLabel = releaseLabel;
