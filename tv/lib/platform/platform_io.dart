// The apps' side of platform.dart.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;

import '../release.dart';

export '../release.dart' show releaseLabel;

/// The game's own address on revision, which keeps its players' feedback.
final revisionOrigin = Uri.parse('https://conquest.creationix.com');

/// How revision counts what the apps send: a test build's or the store's.
const revisionChannel = kDebugMode || kProfileMode ? 'test' : 'store';

/// Tim's rule for the apps: a store build never sends anything without the
/// player's explicit opt-in. Nothing goes on its own or in the background,
/// and a rating chosen at the end of a game only opens the card that shows
/// what would be sent, for its Send button. Test builds (debug and profile)
/// may send a middling rating with one tap, as the free web page does.
const sendsOnOneTap = revisionChannel == 'test';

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
