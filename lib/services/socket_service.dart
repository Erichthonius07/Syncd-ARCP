import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import '../config/app_config.dart';
import 'api_log.dart';

// NOTE: every peerId below is the other player's real USERNAME (the server
// routes /user/... destinations by the authenticated username).
typedef SocketSdpCallback = void Function(String peerId, String type, String sdp);
typedef SocketIceCallback = void Function(
    String peerId, String candidate, String? sdpMid, int? sdpMLineIndex);
typedef JsonCallback = void Function(Map<String, dynamic> data);

/// One STOMP connection per app session, opened after login.
///
/// Screens must NOT call [disconnect] when they close; use [leaveRoom].
/// [disconnect] is for logout only.
class SocketService with ChangeNotifier {
  StompClient? _client;
  final Map<String, StompUnsubscribe> _subs = {};

  bool isConnected = false;
  String? lastError;
  String? currentGameCode;
  String? currentUsername;

  // The room we are in, re-sent automatically after a reconnect.
  Map<String, dynamic>? _roomRequest;
  String? _roomAction; // 'open' | 'join'

  // Callbacks used by screens/services.
  SocketSdpCallback? onSdpSignal;
  SocketIceCallback? onIceCandidate;
  JsonCallback? onGameInput;
  JsonCallback? onChatMessage;
  JsonCallback? onInvite;
  JsonCallback? onRoomEvent;

  // ---------------- CONNECT ----------------
  void connect(String jwtToken, {String? username}) {
    currentUsername = username ?? currentUsername;
    if (_client != null) return;

    _client = StompClient(
      config: StompConfig(
        url: AppConfig.wsUrl,
        // Read by WebSocketAuthInterceptor on the STOMP CONNECT frame.
        stompConnectHeaders: {'Authorization': 'Bearer $jwtToken'},
        webSocketConnectHeaders: {'Authorization': 'Bearer $jwtToken'},
        reconnectDelay: const Duration(seconds: 3),
        heartbeatIncoming: const Duration(seconds: 10),
        heartbeatOutgoing: const Duration(seconds: 10),
        connectionTimeout: const Duration(seconds: 8),
        onConnect: _onConnect,
        onDisconnect: (_) => _markDisconnected('disconnected'),
        onWebSocketDone: () => _markDisconnected('connection closed'),
        onStompError: (f) {
          // STOMP escapes ':' in header values as '\c'.
          lastError = (f.headers['message'] ?? f.body ?? 'STOMP error').replaceAll(r'\c', ':');
          debugPrint('⚠️ STOMP ERROR: $lastError');
          _log('ERROR from server', ok: false, detail: lastError);
          // A rejected token will not get better by retrying: stop and let
          // the user log in again.
          final e = lastError!.toLowerCase();
          if (!isConnected && (e.contains('auth') || e.contains('token'))) {
            _client?.deactivate();
            _client = null;
          }
          notifyListeners();
        },
        onWebSocketError: (e) {
          lastError = 'Cannot reach ${AppConfig.serverHost}';
          debugPrint('⚠️ WS ERROR: $e');
          _log('CONNECT ${AppConfig.wsUrl}', ok: false, detail: '$e');
          notifyListeners();
        },
      ),
    );
    _log('CONNECTING ${AppConfig.wsUrl}');
    _client!.activate();
  }

  static void _log(String label, {bool ok = true, String? detail}) =>
      ApiLog.add(ApiLogEntry(kind: 'WS', label: label, ok: ok, detail: detail));

  /// Completes with true once connected (or false after [timeout]).
  Future<bool> waitUntilConnected({Duration timeout = const Duration(seconds: 8)}) async {
    if (isConnected) return true;
    final c = Completer<bool>();
    void listener() {
      if (isConnected && !c.isCompleted) c.complete(true);
    }

    addListener(listener);
    final timer = Timer(timeout, () {
      if (!c.isCompleted) c.complete(false);
    });
    final ok = await c.future;
    timer.cancel();
    removeListener(listener);
    return ok;
  }

  /// Kept for older screens; the socket is opened by the login flow now.
  void connectIfNeeded() {
    if (!isConnected) debugPrint('connectIfNeeded: not connected (login opens the socket)');
  }

  void _markDisconnected(String why) {
    if (!isConnected) return;
    isConnected = false;
    _subs.clear(); // server-side subscriptions die with the connection
    debugPrint('❌ SOCKET $why');
    _log('DISCONNECTED', ok: false, detail: why);
    notifyListeners();
  }

  void _onConnect(StompFrame frame) {
    isConnected = true;
    lastError = null;
    _subs.clear();
    debugPrint('✅ SOCKET CONNECTED as $currentUsername');
    _log('CONNECTED as $currentUsername');

    _sub('/user/queue/webrtc/sdp', (d) {
      final from = (d['fromUser'] ?? '').toString();
      final type = (d['type'] ?? '').toString();
      onSdpSignal?.call(from, type, (d['sdp'] ?? '').toString());
    });

    _sub('/user/queue/webrtc/ice', (d) {
      final from = (d['fromUser'] ?? '').toString();
      final idx = d['sdpMLineIndex'];
      onIceCandidate?.call(
        from,
        (d['candidate'] ?? '').toString(),
        d['sdpMid']?.toString(),
        idx is num ? idx.toInt() : int.tryParse('$idx'),
      );
    });

    _sub('/user/queue/messages', (d) => onChatMessage?.call(d));
    _sub('/user/queue/invites', (d) => onInvite?.call(d));
    _sub('/user/queue/room', (d) => onRoomEvent?.call(d));

    if (currentGameCode != null) _subscribeGame(currentGameCode!);

    // Reconnect handling: put ourselves back in the room we were in.
    if (_roomRequest != null && _roomAction != null) {
      _send('/app/room/$_roomAction', _roomRequest!);
    }
    notifyListeners();
  }

  void _sub(String dest, void Function(Map<String, dynamic>) handler) {
    if (_client == null || _subs.containsKey(dest)) return;
    _subs[dest] = _client!.subscribe(
      destination: dest,
      callback: (frame) {
        if (frame.body == null) return;
        if (!dest.contains('webrtc')) _log('RECEIVED $dest', detail: ApiLog.preview(frame.body!, 160));
        try {
          handler(jsonDecode(frame.body!) as Map<String, dynamic>);
        } catch (e) {
          debugPrint('Bad message on $dest: $e');
        }
      },
    );
  }

  void _unsub(String dest) {
    final u = _subs.remove(dest);
    try {
      u?.call();
    } catch (_) {}
  }

  void _subscribeGame(String gameCode) {
    _sub('/topic/room/$gameCode', (d) => onRoomEvent?.call(d));
    _sub('/topic/game/$gameCode', (d) => onGameInput?.call(d));
  }

  // ---------------- SEND ----------------
  bool _send(String dest, Map<String, dynamic> body) {
    if (!isConnected || _client == null) {
      debugPrint('Not connected, dropped message to $dest');
      _log('SEND $dest', ok: false, detail: 'Not connected, message dropped');
      return false;
    }
    if (!dest.contains('signal')) _log('SEND $dest');
    _client!.send(
      destination: dest,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );
    return true;
  }

  void setGameCode(String gameCode) {
    final code = gameCode.trim().toUpperCase();
    if (currentGameCode != null && currentGameCode != code) {
      _unsub('/topic/room/$currentGameCode');
      _unsub('/topic/game/$currentGameCode');
    }
    currentGameCode = code;
    if (isConnected) _subscribeGame(code);
  }

  // ---- Rooms ----
  /// Host: open the live room for a lobby created via REST.
  /// [layout]: 'auto' (halves for 2 players) or 'corners' (always quadrants).
  void openRoom(String gameCode, int maxPlayers, {String layout = 'auto'}) {
    setGameCode(gameCode);
    _roomAction = 'open';
    _roomRequest = {'gameCode': currentGameCode, 'maxPlayers': maxPlayers, 'layout': layout};
    _send('/app/room/open', _roomRequest!);
  }

  /// Guest: join a room. The server answers on onRoomEvent with the slot
  /// it assigned (or event == 'ERROR').
  void joinRoom(String gameCode, {int? preferredSlot}) {
    setGameCode(gameCode);
    _roomAction = 'join';
    _roomRequest = {
      'gameCode': currentGameCode,
      if (preferredSlot != null) 'preferredSlot': preferredSlot,
    };
    _send('/app/room/join', _roomRequest!);
  }

  /// Host only: remove a guest from the room.
  void sendKick(String gameCode, String username) {
    _send('/app/room/kick', {'gameCode': gameCode, 'username': username});
  }

  void leaveRoom() {
    final code = currentGameCode;
    if (code != null) {
      _send('/app/room/leave', {'gameCode': code});
      _unsub('/topic/room/$code');
      _unsub('/topic/game/$code');
    }
    _roomRequest = null;
    _roomAction = null;
    currentGameCode = null;
  }

  // ---- Game ----
  void sendInput(String input) {
    _send('/app/game/input', {'gameCode': currentGameCode, 'inputData': input});
  }

  void sendSdpSignal(String peerId, String type, String sdp) {
    _send('/app/game/signal/sdp', {
      'gameCode': currentGameCode,
      'peerId': peerId,
      'type': type,
      'sdp': sdp,
    });
  }

  void sendIceCandidate(String peerId, String candidate, String? sdpMid, int? sdpMLineIndex) {
    _send('/app/game/signal/ice', {
      'gameCode': currentGameCode,
      'peerId': peerId,
      'candidate': candidate,
      'sdpMid': sdpMid,
      'sdpMLineIndex': sdpMLineIndex,
    });
  }

  // ---- Social ----
  bool sendChat(String toUser, String text) =>
      _send('/app/chat/send', {'to': toUser, 'text': text});

  void sendInvite(String toUser, String gameCode) {
    _send('/app/game/invite', {'toUser': toUser, 'gameCode': gameCode});
  }

  // ---------------- DISCONNECT (logout only) ----------------
  void disconnect() {
    leaveRoom();
    for (final u in _subs.values) {
      try {
        u();
      } catch (_) {}
    }
    _subs.clear();
    _client?.deactivate();
    _client = null;
    isConnected = false;
    currentUsername = null;
    notifyListeners();
  }
}
