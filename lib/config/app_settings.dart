import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device preferences from the Settings screen, kept in shared_preferences.
class AppSettings {
  AppSettings._();

  static const _kInvites = 'settings.inviteAlerts';
  static const _kHaptics = 'settings.haptics';

  /// Show a pop-up when a friend invites you to a game.
  static bool inviteAlerts = true;

  /// Vibrate on button presses.
  static bool haptics = true;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      inviteAlerts = prefs.getBool(_kInvites) ?? true;
      haptics = prefs.getBool(_kHaptics) ?? true;
    } catch (e) {
      debugPrint('Settings load failed: $e');
    }
  }

  static Future<void> setInviteAlerts(bool v) async {
    inviteAlerts = v;
    await _save(_kInvites, v);
  }

  static Future<void> setHaptics(bool v) async {
    haptics = v;
    await _save(_kHaptics, v);
  }

  static Future<void> _save(String key, bool v) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, v);
    } catch (e) {
      debugPrint('Settings save failed: $e');
    }
  }
}
