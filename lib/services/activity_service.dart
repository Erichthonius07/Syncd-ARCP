import 'package:flutter/material.dart';
import 'api_client.dart';

enum ActivityType { game, friend, message, other }

class ActivityItem {
  final String text;
  final DateTime timestamp;
  final ActivityType type;

  ActivityItem({required this.text, required this.timestamp, required this.type});
}

/// Activity log backed by /api/activity.
class ActivityService extends ChangeNotifier {
  String? _username;
  List<ActivityItem> _activityItems = [];

  List<ActivityItem> get activityItems => _activityItems;

  void attach(String username) {
    _username = username;
    refresh();
  }

  Future<void> refresh() async {
    if (_username == null) return;
    try {
      final r = await ApiClient.get('/api/activity', {'username': _username});
      final data = ApiClient.decode(r) as List<dynamic>;
      _activityItems = data.map((a) {
        final text = (a['message'] ?? '').toString();
        return ActivityItem(
          text: text,
          timestamp: DateTime.tryParse('${a['timestamp']}') ?? DateTime.now(),
          type: _guessType(text),
        );
      }).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      notifyListeners();
    } catch (e) {
      debugPrint('Activity load failed: $e');
    }
  }

  /// Records an event (e.g. "Hosted game ABCD") for the current user.
  Future<void> log(String message) async {
    if (_username == null) return;
    _activityItems.insert(
        0, ActivityItem(text: message, timestamp: DateTime.now(), type: _guessType(message)));
    notifyListeners();
    try {
      await ApiClient.post('/api/activity/add',
          query: {'username': _username, 'message': message});
    } catch (e) {
      debugPrint('Activity log failed: $e');
    }
  }

  Future<void> clearActivities() async {
    _activityItems.clear();
    notifyListeners();
    if (_username == null) return;
    try {
      await ApiClient.delete('/api/activity/all', {'username': _username});
    } catch (e) {
      debugPrint('Activity clear failed: $e');
    }
  }

  static ActivityType _guessType(String text) {
    final t = text.toLowerCase();
    if (t.contains('game') || t.contains('host') || t.contains('join') || t.contains('play')) {
      return ActivityType.game;
    }
    if (t.contains('friend') || t.contains('request')) return ActivityType.friend;
    if (t.contains('message') || t.contains('chat')) return ActivityType.message;
    return ActivityType.other;
  }
}
