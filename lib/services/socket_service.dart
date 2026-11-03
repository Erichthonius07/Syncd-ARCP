import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

// Same typedefs as before, so host_screen / guest_lobby_screen keep working.
// NOTE: peerId == the other player's real USERNAME (not "guest_1").
typedef SdpSignalCallback = void Function(String peerId, String sdp);
typedef IceCandidateCallback = void Function(String peerId, String candidate);
typedef GameInputCallback = void Function(Map<String, dynamic> input);
typedef ChatCallback = void Function(Map<String, dynamic> message);
typedef InviteCallback = void Function(Map<String, dynamic> invite);

class SocketService with ChangeNotifier {
  // ---- CONFIG: change this to your backend address ----
  // Android emulator -> 10.0.2.2 | real phone -> your laptop's LAN IP
  // (run `ipconfig` on Windows) | later -> your public/hosted server.
  static String serverHost = '10.0.2.2:8080';
  static String get wsUrl => 'ws://$serverHost/ws-sync/websocket';

  StompClient? _client;
  final List<void Function({Map<String, String>? unsubscribeHeaders})> _subs = [];

  bool isConnected = false;
  String? currentGameCode;
  String? currentUsername;

  // Callbacks used by screens
  SdpSignalCallback? onSdpSignal;
  IceCandidateCallback? onIceCandidate;
  GameInputCallback? onGameInput;
  ChatCallback? onChatMessage;
  InviteCallback? onInvite;

  // ---------------- CONNECT ----------------
  void connect(String jwtToken, {String? username}) {
    if (isConnected || _client != null) return;
    currentUsername = username ?? currentUsername;

    _client = StompClient(
      config: StompConfig(
        url: wsUrl,
        // Your WebSocketAuthInterceptor must read this header.
        stompConnectHeaders: {'Authorization': 'Bearer $jwtToken'},
        webSocketConnectHeaders: {'Authorization': 'Bearer $jwtToken'},
        reconnectDelay: const Duration(seconds: 5),
        heartbeatIncoming: const Duration(seconds: 10),
        heartbeatOutgoing: const Duration(seconds: 10),
        onConnect: _onConnect,
        onDisconnect: (_) {
          isConnected = false;
          debugPrint('❌ SOCKET DISCONNECTED');
          notifyListeners();
        },
        onStompError: (f) => debugPrint('⚠️ STOMP ERROR: ${f.body}'),
        onWebSocketError: (e) => debugPrint('⚠️ WS ERROR: $e'),
      ),
    );
    _client!.activate();
  }

  void connectIfNeeded() {
    // Needs a real token now; login screen must call connect(token, username: ...)
    if (!isConnected) {
      debugPrint('connectIfNeeded: not connected, login first');
    }
  }

  void _onConnect(StompFrame frame) {
    isConnected = true;
    debugPrint('✅ SOCKET CONNECTED');

    _sub('/user/queue/webrtc/sdp', (d) {
      // server sets fromUser to the sender's username
      final from = (d['fromUser'] ?? d['peerId'] ?? '').toString();
      onSdpSignal?.call(from, (d['sdp'] ?? '').toString());
    });

    _sub('/user/queue/webrtc/ice', (d) {
      final from = (d['fromUser'] ?? d['peerId'] ?? '').toString();
      // candidate may be a JSON string or a field; pass it through as string
      final cand = d['candidate'];
      onIceCandidate?.call(
          from, cand is String ? cand : jsonEncode(cand));
    });

    _sub('/user/queue/messages', (d) => onChatMessage?.call(d));
    _sub('/user/queue/invites', (d) => onInvite?.call(d));

    if (currentGameCode != null) _subscribeLobby(currentGameCode!);
    notifyListeners();
  }

  void _sub(String dest, void Function(Map<String, dynamic>) handler) {
    final unsub = _client!.subscribe(
      destination: dest,
      callback: (frame) {
        if (frame.body == null) return;
        try {
          handler(jsonDecode(frame.body!) as Map<String, dynamic>);
        } catch (e) {
          debugPrint('Bad message on $dest: $e');
        }
      },
    );
    _subs.add(unsub);
  }

  void _subscribeLobby(String gameCode) {
    _sub('/topic/game/$gameCode', (d) => onGameInput?.call(d));
  }

  // ---------------- SEND ----------------
  void _send(String dest, Map<String, dynamic> body) {
    if (!isConnected || _client == null) {
      debugPrint('Not connected, dropped message to $dest');
      return;
    }
    _client!.send(
      destination: dest,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );
  }

  void setGameCode(String gameCode) {
    currentGameCode = gameCode;
    if (isConnected) _subscribeLobby(gameCode);
  }

  void sendInput(String input) {
    _send('/app/game/input', {
      'gameCode': currentGameCode,
      'inputData': input,
    });
  }

  // peerId = target player's USERNAME
  void sendSdpSignal(String peerId, String sdp) {
    _send('/app/game/signal/sdp', {
      'peerId': peerId,
      'toUser': peerId,
      'sdp': sdp,
    });
  }

  void sendIceCandidate(String peerId, String candidate) {
    _send('/app/game/signal/ice', {
      'peerId': peerId,
      'toUser': peerId,
      'candidate': candidate,
    });
  }

  void sendChat(String toUser, String text) {
    _send('/app/chat/send', {'to': toUser, 'text': text});
  }

  void sendInvite(String toUser, String gameCode) {
    _send('/app/game/invite', {'toUser': toUser, 'gameCode': gameCode});
  }

  // ---------------- DISCONNECT ----------------
  void disconnect() {
    for (final u in _subs) {
      try {
        u();
      } catch (_) {}
    }
    _subs.clear();
    _client?.deactivate();
    _client = null;
    isConnected = false;
    currentGameCode = null;
    notifyListeners();
  }
}