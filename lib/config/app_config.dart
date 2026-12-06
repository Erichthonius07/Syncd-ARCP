import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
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
/// For the public server just type its https address on the login screen,
/// e.g. https://syncd-backend.onrender.com (https = secure connection).
/// TURN servers come from the backend (GET /api/ice), so they can be changed
/// on the server without rebuilding the app.
///
/// Defaults: 10.0.2.2:8080 is "the host machine" as seen from the Android
/// emulator. On a real phone use your laptop's LAN IP (`ipconfig` on Windows).
class AppConfig {
  AppConfig._();

  static const _hostKey = 'syncd_server_host';
  static const _tlsKey = 'syncd_server_tls';

  /// Loads a server address saved from the login screen (overrides the default).
  static Future<void> load() async {
    // A build can carry the server address (GitHub Action: --dart-define
    // SYNCD_HOST=https://...), so friends' phones work without typing it.
    final built = _parse(const String.fromEnvironment('SYNCD_HOST'));
    if (built != null) {
      serverHost = built.host;
      useTls = built.tls || useTls;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_hostKey);
      if (saved != null && saved.isNotEmpty) serverHost = saved;
      final tls = prefs.getBool(_tlsKey);
      if (tls != null) useTls = tls;
    } catch (_) {}
  }

  /// Changes and remembers the server address, e.g. "192.168.1.20:8080" or
  /// "https://syncd-backend.onrender.com".
  /// https:// (or a plain domain name without a port) = secure connection.
  static Future<void> setServerHost(String host) async {
    final parsed = _parse(host);
    if (parsed == null) return;
    serverHost = parsed.host;
    useTls = parsed.tls;
    _iceFetched = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_hostKey, parsed.host);
      await prefs.setBool(_tlsKey, parsed.tls);
    } catch (_) {}
  }

  /// "https://x.onrender.com/" -> (x.onrender.com, tls); null if empty.
  static ({String host, bool tls})? _parse(String host) {
    var h = host.trim();
    final scheme = RegExp(r'^(https?|wss?)://', caseSensitive: false).firstMatch(h)?.group(1)?.toLowerCase();
    h = h.replaceFirst(RegExp(r'^(https?|wss?)://', caseSensitive: false), '');
    while (h.endsWith('/')) {
      h = h.substring(0, h.length - 1);
    }
    if (h.isEmpty) return null;
    bool tls;
    if (scheme != null) {
      tls = scheme == 'https' || scheme == 'wss';
    } else {
      // "1.2.3.4:8080", "localhost", "10.0.2.2:8080" -> plain; "myapp.onrender.com" -> secure.
      final hasPort = RegExp(r':\d+$').hasMatch(h);
      final isIp = RegExp(r'^\d+\.\d+\.\d+\.\d+(:\d+)?$').hasMatch(h);
      tls = !hasPort && !isIp && h.contains('.') && !h.startsWith('localhost');
    }
    return (host: h, tls: tls);
  }

  /// The address as the user would type it (shown on screens).
  static String get displayServer => useTls ? 'https://$serverHost' : serverHost;

  static String serverHost = '10.0.2.2:8080';

  static bool useTls = const bool.fromEnvironment('SYNCD_TLS', defaultValue: false);

  static String get httpBase => '${useTls ? 'https' : 'http'}://$serverHost';

  /// Spring's SockJS endpoint also accepts a raw WebSocket on /websocket.
  static String get wsUrl => '${useTls ? 'wss' : 'ws'}://$serverHost/ws-sync/websocket';

  static const String _turnUrl = String.fromEnvironment('SYNCD_TURN_URL');
  static const String _turnUser = String.fromEnvironment('SYNCD_TURN_USER');
  static const String _turnPass = String.fromEnvironment('SYNCD_TURN_PASS');

  /// TURN servers handed out by the backend (GET /api/ice).
  static List<Map<String, dynamic>> _serverIce = [];
  static bool _iceFetched = false;

  /// Fetches the backend's TURN settings once per server (3 s max).
  static Future<void> loadIceServers() async {
    if (_iceFetched) return;
    try {
      final res = await http.get(Uri.parse('$httpBase/api/ice')).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final list = body is Map ? body['iceServers'] : null;
        if (list is List) {
          _serverIce = [
            for (final e in list)
              if (e is Map) Map<String, dynamic>.from(e),
          ];
        }
        _iceFetched = true;
      }
    } catch (e) {
      debugPrint('Could not load ICE servers: $e');
    }
  }

  /// STUN is enough on the same Wi-Fi and for most homes. For strict NATs
  /// (some mobile data networks) a TURN server relays the video; it comes
  /// from the backend or from --dart-define.
  static List<Map<String, dynamic>> get iceServers => [
        ..._serverIce,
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
