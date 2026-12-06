import 'dart:async';
import 'package:flutter/material.dart';
import 'api_client.dart';
import 'socket_service.dart';

class Message {
  final String text;
  final bool isMe;
  final String senderName;

  Message({required this.text, required this.isMe, required this.senderName});
}

/// Chat: history from GET /api/chat/{friend}, live messages over STOMP.
///
/// Squad group chats use the key `squad:<id>` (history from
/// GET /api/squads/{id}/messages, sent to every member by the server).
class ChatService extends ChangeNotifier {
  String? _me;
  SocketService? _socket;

  static const squadPrefix = 'squad:';
  static String squadChatId(String squadId) => '$squadPrefix$squadId';

  /// friend (or `squad:<id>`) -> messages, NEWEST FIRST (the chat ListView is reversed).
  final Map<String, List<Message>> _conversations = {};
  final Set<String> _loading = {};
  /// Conversations whose history came back from the server this session.
  final Set<String> _loaded = {};
  final Map<String, int> _retries = {};

  /// Called for every incoming message: (conversation key, sender, text).
  void Function(String chatKey, String from, String text)? onNewMessage;

  void attach(String username, SocketService socket) {
    if (_me != username) {
      _conversations.clear();
      _loaded.clear();
    }
    _me = username;
    _socket = socket;
    socket.onChatMessage = _onIncoming;
  }

  void detach() {
    _socket?.onChatMessage = null;
    _socket = null;
    _me = null;
    _conversations.clear();
    _loaded.clear();
    _retries.clear();
  }

  /// Messages for one chat. History is fetched from the server the first
  /// time (even if a live message already arrived, which used to skip it).
  List<Message> getConversation(String friendName) {
    final list = _conversations.putIfAbsent(friendName, () => []);
    if (!_loaded.contains(friendName) && !_loading.contains(friendName)) {
      // Not during build: _loadHistory may notify listeners.
      scheduleMicrotask(() => _loadHistory(friendName));
    }
    return list;
  }

  /// Re-reads a chat from the server (called when a chat screen opens).
  void refresh(String friendName) {
    _loaded.remove(friendName);
    _retries.remove(friendName);
    if (!_loading.contains(friendName)) scheduleMicrotask(() => _loadHistory(friendName));
  }

  Future<void> _loadHistory(String friend) async {
    if (_me == null || _loading.contains(friend)) return;
    _loading.add(friend);
    final before = List<Message>.of(_conversations[friend] ?? const []);
    try {
      final r = friend.startsWith(squadPrefix)
          ? await ApiClient.get('/api/squads/${friend.substring(squadPrefix.length)}/messages')
          : await ApiClient.get('/api/chat/${Uri.encodeComponent(friend)}', {'loggedInUsername': _me});
      final data = ApiClient.decode(r) as List<dynamic>;
      final history = data.map((m) {
        final sender = (m['senderUsername'] ?? '').toString();
        return Message(
          text: (m['content'] ?? '').toString(),
          isMe: sender == _me,
          senderName: sender,
        );
      }).toList();
      // Server sends oldest first and is the full record. Keep only messages
      // that arrived while it was loading (they may not be in it yet).
      final list = _conversations.putIfAbsent(friend, () => []);
      final arrivedMeanwhile = list.where((m) => !before.any((b) => identical(b, m))).toList();
      list
        ..clear()
        ..addAll(arrivedMeanwhile)
        ..addAll(history.reversed);
      _loaded.add(friend);
      _retries.remove(friend);
      notifyListeners();
    } catch (e) {
      debugPrint('Chat history for $friend failed: $e');
      // Server asleep/unreachable for a moment: try again a few times.
      final n = (_retries[friend] ?? 0) + 1;
      _retries[friend] = n;
      if (n <= 5) {
        Timer(Duration(seconds: 2 * n), () {
          if (_me != null && !_loaded.contains(friend)) _loadHistory(friend);
        });
      }
    } finally {
      _loading.remove(friend);
    }
  }

  void _onIncoming(Map<String, dynamic> data) {
    final from = (data['from'] ?? '').toString();
    if (from.isEmpty) return;
    final to = (data['to'] ?? '').toString();
    final key = to.startsWith(squadPrefix) ? to : from;
    final text = (data['text'] ?? '').toString();
    _conversations
        .putIfAbsent(key, () => [])
        .insert(0, Message(text: text, isMe: false, senderName: from));
    notifyListeners();
    onNewMessage?.call(key, from, text);
  }

  /// [to] is a username or a squad chat id (`squad:<id>`).
  void sendMessage(String to, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _conversations
        .putIfAbsent(to, () => [])
        .insert(0, Message(text: trimmed, isMe: true, senderName: _me ?? 'You'));
    notifyListeners();
    final sent = _socket?.sendChat(to, trimmed) ?? false;
    if (!sent) debugPrint('Chat not sent: socket offline');
  }
}
