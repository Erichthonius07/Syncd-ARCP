import 'dart:async';
import 'package:flutter/material.dart';
import 'api_client.dart';

// --- Models ---
class Friend {
  final String name;
  final bool isOnline;

  /// Icon the friend picked (from /api/users/avatars); null = derived from the name.
  final String? chosenAvatar;
  String get avatar => chosenAvatar ?? _getAvatarForName(name);

  Friend({required this.name, this.isOnline = false, this.chosenAvatar});

  static String _getAvatarForName(String name) {
    final avatars = ["👾", "👽", "🤖", "💀", "🐱‍👤", "👺", "🤡", "👻", "🐉", "🦕", "🐺", "🐯", "🕹️", "🎲", "⚡", "🍄", "🍕", "🍔", "🚀", "🪐"];
    if (name.isEmpty) return avatars[0];
    return avatars[name.hashCode.abs() % avatars.length];
  }
}

class FriendRequest {
  final String name;
  final int? id; // backend FriendRequest.id, used to accept/decline
  FriendRequest({required this.name, this.id});
}

class Squad {
  final String id;
  final String name;
  final String creatorName;
  final List<String> memberNames;

  Squad({
    required this.id,
    required this.name,
    required this.creatorName,
    required this.memberNames
  });
}

// --- Service ---
class FriendService extends ChangeNotifier {

  final List<String> _mascots = [
    "👾", "👽", "🤖", "💀", "🐱‍👤",
    "👺", "👹", "🤡", "👻", "🧟",
    "🐉", "🦕", "🐺", "🐯", "🦍",
    "🕹️", "🎲", "⚡", "🍄", "💎",
    "👑", "🧢", "🎧", "🎸", "🚀"
  ];

  String _currentUserName = "";
  late String _currentUserAvatar;

  FriendService() {
    _currentUserAvatar = _generateMascot(_currentUserName);
  }

  String get currentUserName => _currentUserName;
  String get currentUserAvatar => _currentUserAvatar;
  List<String> get availableAvatars => _mascots;

  // Data Lists (filled from /api/friends after login)
  List<Friend> _friends = [];
  List<FriendRequest> _friendRequests = [];

  // Squads come from /api/squads.
  List<Squad> _squads = [];
  Map<String, String> _avatars = {};

  Timer? _presenceTimer;
  bool _requestsLoaded = false;

  /// Called with the senders of friend requests that arrived since the last
  /// check (not on the first load after login).
  void Function(List<String> senders)? onNewRequests;
  String? lastError;

  /// Called after login.
  void attach(String username) {
    _currentUserName = username;
    _currentUserAvatar = _generateMascot(username);
    _squads.clear();
    notifyListeners();
    refresh();
    _presenceTimer?.cancel();
    _requestsLoaded = false;
    // Friends, requests, squads and online status are re-read every 20 s.
    _presenceTimer = Timer.periodic(const Duration(seconds: 20), (_) => refresh());
  }

  Future<void> refresh() async {
    if (_currentUserName.isEmpty) return;
    try {
      final friendsJson = ApiClient.decode(
          await ApiClient.get('/api/friends', {'username': _currentUserName})) as List<dynamic>;
      final requestsJson = ApiClient.decode(
          await ApiClient.get('/api/friends/requests', {'username': _currentUserName})) as List<dynamic>;

      final names = <String>{};
      for (final f in friendsJson) {
        final sender = '${f['sender']}';
        names.add(sender == _currentUserName ? '${f['receiver']}' : sender);
      }
      _friends = names.map((n) => Friend(name: n, chosenAvatar: _avatars[n])).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final before = _friendRequests.map((r) => r.name).toSet();
      _friendRequests = requestsJson
          .map((r) => FriendRequest(name: '${r['sender']}', id: (r['id'] as num?)?.toInt()))
          .toList();
      final arrived = _friendRequests.map((r) => r.name).where((n) => !before.contains(n)).toList();
      if (_requestsLoaded && arrived.isNotEmpty) onNewRequests?.call(arrived);
      _requestsLoaded = true;
      lastError = null;
      notifyListeners();
      await Future.wait([_refreshPresence(), loadSquads(), _loadAvatars()]);
    } catch (e) {
      lastError = '$e';
      debugPrint('Friends load failed: $e');
      notifyListeners();
    }
  }

  /// Online = has an open WebSocket session (GET /api/presence).
  Future<void> _refreshPresence() async {
    if (_friends.isEmpty) return;
    try {
      final r = await ApiClient.get('/api/presence', {'usernames': _friends.map((f) => f.name).join(',')});
      final online = (ApiClient.decode(r) as List<dynamic>).map((e) => '$e').toSet();
      _friends = _friends
          .map((f) => Friend(name: f.name, isOnline: online.contains(f.name), chosenAvatar: f.chosenAvatar))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('Presence failed: $e');
    }
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    super.dispose();
  }

  List<Friend> get friends => _friends;
  List<FriendRequest> get friendRequests => _friendRequests;
  List<Squad> get squads => _squads;

  // --- LOGIC ---

  String _generateMascot(String name) {
    if (name.isEmpty) return "👾";
    int index = name.hashCode.abs() % _mascots.length;
    return _mascots[index];
  }

  /// My icon + friends' icons, saved on the server (/api/users).
  Future<void> _loadAvatars() async {
    try {
      final me = ApiClient.decode(await ApiClient.get('/api/users/me')) as Map<String, dynamic>;
      final mine = me['avatar'];
      if (mine is String && mine.isNotEmpty) _currentUserAvatar = mine;
      if (_friends.isNotEmpty) {
        final r = await ApiClient.get('/api/users/avatars', {'usernames': _friends.map((f) => f.name).join(',')});
        _avatars = (ApiClient.decode(r) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));
        _friends = _friends
            .map((f) => Friend(name: f.name, isOnline: f.isOnline, chosenAvatar: _avatars[f.name]))
            .toList();
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Avatars load failed: $e');
    }
  }

  /// Returns null on success, or an error message.
  Future<String?> updateAvatar(String newAvatar) async {
    final before = _currentUserAvatar;
    _currentUserAvatar = newAvatar;
    notifyListeners();
    try {
      ApiClient.decode(await ApiClient.put('/api/users/me/avatar', json: {'avatar': newAvatar}));
      return null;
    } catch (e) {
      _currentUserAvatar = before;
      notifyListeners();
      return 'Could not save icon: $e';
    }
  }

  /// Returns null on success, or an error message.
  Future<String?> changePassword(String current, String next) async {
    try {
      ApiClient.decode(await ApiClient.post('/api/users/me/password',
          json: {'currentPassword': current, 'newPassword': next}));
      return null;
    } on ApiException catch (e) {
      return _cleanError(e.message);
    }
  }

  // Friend Actions
  Future<void> acceptRequest(FriendRequest request) async {
    _friendRequests.remove(request);
    if (!_friends.any((f) => f.name == request.name)) {
      _friends.add(Friend(name: request.name));
    }
    notifyListeners();
    if (request.id == null) return;
    try {
      ApiClient.decode(await ApiClient.post('/api/friends/accept/${request.id}'));
    } catch (e) {
      debugPrint('Accept failed: $e');
    }
    await refresh();
  }

  Future<void> declineRequest(FriendRequest request) async {
    _friendRequests.remove(request);
    notifyListeners();
    if (request.id == null) return;
    try {
      ApiClient.decode(await ApiClient.post('/api/friends/decline/${request.id}'));
    } catch (e) {
      debugPrint('Decline failed: $e');
    }
  }

  /// Returns null on success, or an error message.
  Future<String?> sendFriendRequest(String name) async {
    final target = name.trim();
    if (target.isEmpty) return 'Enter a username';
    if (target == _currentUserName) return "You can't add yourself";
    try {
      ApiClient.decode(await ApiClient.post('/api/friends/add',
          query: {'sender': _currentUserName, 'receiver': target}));
      return null;
    } on ApiException catch (e) {
      return e.statusCode == 400 || e.statusCode == 409 ? _cleanError(e.message) : e.message;
    }
  }

  static String _cleanError(String body) {
    final m = RegExp(r'"message"\s*:\s*"([^"]+)"').firstMatch(body);
    return m?.group(1) ?? body;
  }

  // Squad Actions (all saved on the server)
  Future<void> loadSquads() async {
    if (_currentUserName.isEmpty) return;
    try {
      final data = ApiClient.decode(await ApiClient.get('/api/squads')) as List<dynamic>;
      _squads = data.map(_squadFromJson).toList();
      notifyListeners();
    } catch (e) {
      debugPrint('Squads load failed: $e');
    }
  }

  static Squad _squadFromJson(dynamic j) => Squad(
        id: '${j['id']}',
        name: '${j['name']}',
        creatorName: '${j['creator']}',
        memberNames: (j['members'] as List<dynamic>? ?? []).map((m) => '$m').toList(),
      );

  Squad? squadById(String id) {
    for (final s in _squads) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _putSquad(Squad squad) {
    final i = _squads.indexWhere((s) => s.id == squad.id);
    if (i == -1) {
      _squads.add(squad);
    } else {
      _squads[i] = squad;
    }
    notifyListeners();
  }

  /// [members] are friends' usernames (you are added automatically).
  /// Returns null on success, or an error message.
  Future<String?> createSquad(String name, List<String> members) async {
    try {
      final j = ApiClient.decode(await ApiClient.post('/api/squads', json: {'name': name, 'members': members}));
      _putSquad(_squadFromJson(j));
      return null;
    } on ApiException catch (e) {
      return _cleanError(e.message);
    }
  }

  Future<String?> addMemberToSquad(String squadId, String memberName) async {
    try {
      final j = ApiClient.decode(
          await ApiClient.post('/api/squads/$squadId/members', json: {'username': memberName}));
      _putSquad(_squadFromJson(j));
      return null;
    } on ApiException catch (e) {
      return _cleanError(e.message);
    }
  }

  /// Creator removes someone else (kick).
  Future<String?> removeMember(String squadId, String memberName) async {
    try {
      ApiClient.decode(await ApiClient.delete(
          '/api/squads/$squadId/members/${Uri.encodeComponent(memberName)}'));
      await loadSquads();
      return null;
    } on ApiException catch (e) {
      return _cleanError(e.message);
    }
  }

  /// Creator deletes the squad for everyone.
  Future<String?> disbandSquad(String squadId) async {
    try {
      ApiClient.decode(await ApiClient.delete('/api/squads/$squadId'));
      _squads.removeWhere((s) => s.id == squadId);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _cleanError(e.message);
    }
  }

  /// Leave the squad yourself.
  Future<String?> leaveSquad(String squadId) async {
    final error = await removeMember(squadId, _currentUserName);
    if (error == null) {
      _squads.removeWhere((s) => s.id == squadId);
      notifyListeners();
    }
    return error;
  }
}
