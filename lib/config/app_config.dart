import 'package:shared_preferences/shared_preferences.dart';

/// Where the app finds the backend, plus WebRTC ICE servers.
///
/// The server address can be changed in the app (login screen > SERVER) and
/// is remembered. It can also be baked in at build time:
///
///   flutter run --dart-define=SYNCD_HOST=192.168.1.20:8080
///   flutter run --dart-define=SYNCD_HOST=api.example.com --dart-define=SYNCD_TLS=true \
///               --dart-define=SYNCD_TURN_URL=turn:turn.example.com:3478 \
///               --dart-define=SYNCD_TURN_USER=syncd --dart-define=SYNCD_TURN_PASS=secret
///
/// Defaults: 10.0.2.2:8080 is "the host machine" as seen from the Android
/// emulator. On a real phone use your laptop's LAN IP (`ipconfig` on Windows).
class AppConfig {
  AppConfig._();

  static const _hostKey = 'syncd_server_host';

  /// Loads a server address saved from the login screen (overrides the default).
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_hostKey);
      if (saved != null && saved.isNotEmpty) serverHost = saved;
    } catch (_) {}
  }

  /// Changes and remembers the server address, e.g. "192.168.1.20:8080".
  static Future<void> setServerHost(String host) async {
    var h = host.trim();
    h = h.replaceFirst(RegExp(r'^(https?|wss?)://'), '');
    if (h.endsWith('/')) h = h.substring(0, h.length - 1);
    if (h.isEmpty) return;
    serverHost = h;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_hostKey, h);
    } catch (_) {}
  }

  static String serverHost =
      const String.fromEnvironment('SYNCD_HOST', defaultValue: '10.0.2.2:8080');

  static bool useTls = const bool.fromEnvironment('SYNCD_TLS', defaultValue: false);

  static String get httpBase => '${useTls ? 'https' : 'http'}://$serverHost';

  /// Spring's SockJS endpoint also accepts a raw WebSocket on /websocket.
  static String get wsUrl => '${useTls ? 'wss' : 'ws'}://$serverHost/ws-sync/websocket';

  static const String _turnUrl = String.fromEnvironment('SYNCD_TURN_URL');
  static const String _turnUser = String.fromEnvironment('SYNCD_TURN_USER');
  static const String _turnPass = String.fromEnvironment('SYNCD_TURN_PASS');

  /// STUN is enough on the same Wi-Fi. Across different networks (mobile
  /// data, strict NATs) a TURN server is required; pass it with --dart-define.
  static List<Map<String, dynamic>> get iceServers => [
        {
          'urls': ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'],
        },
        if (_turnUrl.isNotEmpty)
          {
            'urls': [_turnUrl],
            'username': _turnUser,
            'credential': _turnPass,
          },
      ];
}
