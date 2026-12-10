// What differs between the apps and the web page: the WebSocket to the game
// server, fetching a little text, the sound, and when a page may reload to a
// new version. The apps use dart:io and audioplayers; the page uses the
// browser's own WebSocket, fetch and Web Audio.

export 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart';
