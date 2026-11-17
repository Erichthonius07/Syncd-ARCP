import 'package:flutter/foundation.dart';

/// One backend call (HTTP) or socket event (WS), shown on the API CHECK screen.
class ApiLogEntry {
  final DateTime time;
  final String kind; // HTTP or WS
  final String label; // "GET /api/friends" or "SEND /app/chat/send"
  final int? status; // HTTP status code
  final int? ms;
  final bool ok;
  final String? detail; // error text or a short body preview

  ApiLogEntry({
    required this.kind,
    required this.label,
    required this.ok,
    this.status,
    this.ms,
    this.detail,
  }) : time = DateTime.now();
}

/// Keeps the last 300 calls so you can see if the backend answered,
/// how fast, and what it said when it failed.
class ApiLog extends ChangeNotifier {
  ApiLog._();
  static final ApiLog instance = ApiLog._();

  static const _max = 300;
  final List<ApiLogEntry> _entries = [];

  /// Newest first.
  List<ApiLogEntry> get entries => List.unmodifiable(_entries);

  int get failures => _entries.where((e) => !e.ok).length;

  static void add(ApiLogEntry e) {
    final log = instance;
    log._entries.insert(0, e);
    if (log._entries.length > _max) log._entries.removeLast();
    // May be called during a build (e.g. a screen loading data): notify later.
    Future.microtask(log.notifyListeners);
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  static String preview(String body, [int max = 300]) {
    final b = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return b.length > max ? '${b.substring(0, max)}…' : b;
  }
}
