// The apps' side of platform.dart.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

export '../release.dart' show releaseLabel;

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
