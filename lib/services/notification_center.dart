import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/app_settings.dart';
import 'api_client.dart';
import 'session.dart';

class GameInviteItem {
  final String from;
  final String gameCode;
  final DateTime time;
  GameInviteItem({required this.from, required this.gameCode, DateTime? time}) : time = time ?? DateTime.now();
}

/// Everything that should get your attention: game invites, new chat
/// messages and friend requests.
///
/// * App open: an in-app banner (and unread badges / inbox entries).
/// * App in the background: a phone notification (NotificationHelper.kt).
///   Tapping it opens the right screen.
///
/// The app has to be running (in the foreground or background) to receive
/// these: there is no push service, so a killed app gets nothing until it
/// is opened again; missed game invites are then loaded from /api/invites.
class NotificationCenter extends ChangeNotifier with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.syncd/accessibility');

  final List<GameInviteItem> _invites = [];
  final Map<String, int> _unread = {};
  bool _foreground = true;
  int _nextId = 1000;
  bool _observing = false;

  /// Conversation currently on screen (no alerts for it).
  String? openChat;

  /// Set by main.dart: opens the screen for a tapped notification.
  void Function(String payload)? onOpenPayload;

  List<GameInviteItem> get invites => List.unmodifiable(_invites);
  int unreadFor(String chatKey) => _unread[chatKey] ?? 0;
  int get totalUnread => _unread.values.fold(0, (a, b) => a + b);

  void attach() {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'notificationTapped' && call.arguments is String) {
        onOpenPayload?.call(call.arguments as String);
      }
      return null;
    });
    _requestPermission();
    loadInvites();
    _consumeLaunchPayload();
  }

  void detach() {
    _invites.clear();
    _unread.clear();
    openChat = null;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) loadInvites(); // pick up anything missed
  }

  Future<void> _requestPermission() async {
    try {
      await _channel.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  Future<void> _consumeLaunchPayload() async {
    try {
      final payload = await _channel.invokeMethod<String>('getLaunchPayload');
      if (payload != null) onOpenPayload?.call(payload);
    } catch (_) {}
  }

  static Future<bool> notificationsEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('notificationsEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------ invites
  Future<void> loadInvites() async {
    try {
      final data = ApiClient.decode(await ApiClient.get('/api/invites')) as List<dynamic>;
      final fresh = data
          .map((i) => GameInviteItem(
                from: '${i['fromUser']}',
                gameCode: '${i['gameCode']}',
                time: DateTime.tryParse('${i['sentAt']}')?.toLocal(),
              ))
          .toList();
      _invites
        ..clear()
        ..addAll(fresh);
      notifyListeners();
    } catch (e) {
      debugPrint('Invites load failed: $e');
    }
  }

  void onInvite(Map<String, dynamic> data) {
    final from = '${data['fromUser']}';
    final code = '${data['gameCode']}';
    _invites.removeWhere((i) => i.gameCode == code);
    _invites.insert(0, GameInviteItem(from: from, gameCode: code));
    notifyListeners();
    if (!AppSettings.inviteAlerts) return;
    _alert(
      title: '$from invited you to play',
      body: 'Game code $code. Tap to join.',
      payload: 'invite:$code',
      actionLabel: 'JOIN',
    );
  }

  Future<void> dismissInvite(String gameCode) async {
    _invites.removeWhere((i) => i.gameCode == gameCode);
    notifyListeners();
    try {
      await ApiClient.delete('/api/invites/$gameCode');
    } catch (_) {}
  }

  // ------------------------------------------------------------ messages
  /// [chatKey] is the friend's username or `squad:<id>`; [title] is what to show.
  void onMessage(String chatKey, String from, String text, {String? title}) {
    if (openChat == chatKey && _foreground) return;
    _unread[chatKey] = unreadFor(chatKey) + 1;
    notifyListeners();
    _alert(
      title: title == null ? from : '$from in $title',
      body: text,
      payload: 'chat:$chatKey',
      actionLabel: 'OPEN',
    );
  }

  void markRead(String chatKey) {
    if (_unread.remove(chatKey) != null) notifyListeners();
  }

  // ------------------------------------------------------------ friends
  void onFriendRequests(List<String> newSenders) {
    for (final s in newSenders) {
      _alert(title: 'Friend request', body: '$s wants to be your friend', payload: 'inbox', actionLabel: 'VIEW');
    }
  }

  // ------------------------------------------------------------ output
  Future<void> _alert({
    required String title,
    required String body,
    required String payload,
    required String actionLabel,
  }) async {
    if (_foreground) {
      appMessengerKey.currentState?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text('$title\n$body', maxLines: 3, overflow: TextOverflow.ellipsis),
        action: SnackBarAction(label: actionLabel, onPressed: () => onOpenPayload?.call(payload)),
      ));
      return;
    }
    try {
      await _channel.invokeMethod('showNotification', {
        'id': _nextId++,
        'title': title,
        'body': body,
        'payload': payload,
      });
    } catch (e) {
      debugPrint('Notification failed: $e');
    }
  }

  @override
  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
