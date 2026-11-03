import 'dart:async';
import 'package:flutter/material.dart';
import 'api_client.dart';

// --- Models ---
class Friend {
  final String name;
  final bool isOnline;
  String get avatar => _getAvatarForName(name);

  Friend({required this.name, this.isOnline = false});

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

  // Squads have no backend yet: kept on the device for this session.
  final List<Squad> _squads = [];

  Timer? _presenceTimer;
  String? lastError;

  /// Called after login.
  void attach(String username) {
    _currentUserName = username;
    _currentUserAvatar = _generateMascot(username);
    _squads.clear();
    notifyListeners();
    refresh();
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 20), (_) => _refreshPresence());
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
      _friends = names.map((n) => Friend(name: n)).toList()..sort((a, b) => a.name.compareTo(b.name));
      _friendRequests = requestsJson
          .map((r) => FriendRequest(name: '${r['sender']}', id: (r['id'] as num?)?.toInt()))
          .toList();
      lastError = null;
      notifyListeners();
      await _refreshPresence();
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
      _friends = _friends.map((f) => Friend(name: f.name, isOnline: online.contains(f.name))).toList();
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

  void updateProfile(String newName) => updateName(newName);

  void updateName(String newName) {
    _currentUserName = newName;
    _currentUserAvatar = _generateMascot(newName);
    notifyListeners();
  }

  void updateAvatar(String newAvatar) {
    _currentUserAvatar = newAvatar;
    notifyListeners();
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

  // Squad Actions
  void createSquad(String name, List<String> members) {
    final newSquad = Squad(
        id: DateTime.now().toString(),
        name: name,
        creatorName: _currentUserName,
        memberNames: members
    );
    _squads.add(newSquad);
    notifyListeners();
  }

  void addMemberToSquad(String squadId, String memberName) {
    final squadIndex = _squads.indexWhere((s) => s.id == squadId);
    if (squadIndex != -1) {
      final oldSquad = _squads[squadIndex];
      // MAX 4 CHECK
      if (!oldSquad.memberNames.contains(memberName) && oldSquad.memberNames.length < 4) {
        final newMembers = List<String>.from(oldSquad.memberNames)..add(memberName);
        _squads[squadIndex] = Squad(
            id: oldSquad.id, name: oldSquad.name, creatorName: oldSquad.creatorName, memberNames: newMembers
        );
        notifyListeners();
      }
    }
  }

  // Remove someone else (Kick)
  void removeMember(String squadId, String memberName) {
    final squadIndex = _squads.indexWhere((s) => s.id == squadId);
    if (squadIndex != -1) {
      final oldSquad = _squads[squadIndex];
      final newMembers = List<String>.from(oldSquad.memberNames)..remove(memberName);

      _squads[squadIndex] = Squad(
          id: oldSquad.id, name: oldSquad.name, creatorName: oldSquad.creatorName, memberNames: newMembers
      );
      notifyListeners();
    }
  }

  // NEW: LEAVE SQUAD (Self)
  // Removes the squad from your view entirely
  void leaveSquad(String squadId) {
    _squads.removeWhere((s) => s.id == squadId);
    notifyListeners();
  }
}