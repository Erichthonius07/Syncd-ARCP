import 'package:flutter/material.dart';
import 'api_client.dart';

/// Real login/register against Nehal's /api/auth endpoints.
///
/// The token lives in memory only (no secure storage package yet), so the
/// app asks for login again after a restart.
class AuthService with ChangeNotifier {
  String? _token;
  String? _username;

  bool get isAuthenticated => _token != null;
  String? get token => _token;
  String? get username => _username;

  Future<bool> checkLoginStatus() async => isAuthenticated;

  /// Returns null on success, or an error message to show.
  Future<String?> login(String username, String password) async {
    try {
      final r = await ApiClient.post('/api/auth/login',
          json: {'username': username, 'password': password});
      if (r.statusCode == 401) {
        return r.body.isNotEmpty ? r.body : 'Wrong username or password';
      }
      final data = ApiClient.decode(r) as Map<String, dynamic>;
      final token = data['token'] as String?;
      if (token == null || token.isEmpty) return 'Server sent no token';
      _token = token;
      _username = username;
      ApiClient.token = token;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Returns null on success, or an error message to show.
  ///
  /// The backend requires a unique email; the login screen has no email
  /// field yet, so a placeholder derived from the username is used.
  Future<String?> register(String username, String password, {String? email}) async {
    try {
      final r = await ApiClient.post('/api/auth/register', json: {
        'username': username,
        'email': email ?? '${username.toLowerCase()}@syncd.local',
        'password': password,
      });
      if (r.statusCode >= 400) return 'Registration failed (HTTP ${r.statusCode})';
      final msg = r.body.trim();
      if (msg.toLowerCase().contains('successfully')) return null;
      return msg.isEmpty ? 'Registration failed' : msg;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<void> logout() async {
    _token = null;
    _username = null;
    ApiClient.token = null;
    notifyListeners();
  }
}
