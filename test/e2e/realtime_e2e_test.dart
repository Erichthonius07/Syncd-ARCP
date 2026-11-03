// End-to-end check of the Flutter services against a RUNNING backend.
//
//   cd backend && mvn spring-boot:run            (or spring-boot:test-run -Dspring-boot.run.profiles=test)
//   SYNCD_E2E_HOST=localhost:8080 flutter test test/e2e
//
// Skipped automatically when SYNCD_E2E_HOST is not set.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_sync_d/config/app_config.dart';
import 'package:frontend_sync_d/services/api_client.dart';
import 'package:frontend_sync_d/services/auth_service.dart';
import 'package:frontend_sync_d/services/chat_service.dart';
import 'package:frontend_sync_d/services/socket_service.dart';

Future<T> waitFor<T>(Completer<T> c, String what) =>
    c.future.timeout(const Duration(seconds: 8), onTimeout: () => throw TimeoutException(what));

void main() {
  final host = Platform.environment['SYNCD_E2E_HOST'];

  test('login -> STOMP -> room -> signaling -> chat (two users)', () async {
    AppConfig.serverHost = host!;
    final suffix = Random().nextInt(1 << 30).toString();
    final hostName = 'h$suffix', guestName = 'g$suffix';

    // ---- register + login (real HTTP)
    final hostAuth = AuthService(), guestAuth = AuthService();
    expect(await hostAuth.register(hostName, 'secret123'), isNull);
    expect(await guestAuth.register(guestName, 'secret123'), isNull);
    expect(await hostAuth.login(hostName, 'wrong'), isNotNull);
    expect(await hostAuth.login(hostName, 'secret123'), isNull);
    expect(await guestAuth.login(guestName, 'secret123'), isNull);

    // ---- connect both sockets with their JWTs
    final hostSock = SocketService()..connect(hostAuth.token!, username: hostName);
    final guestSock = SocketService()..connect(guestAuth.token!, username: guestName);
    expect(await hostSock.waitUntilConnected(), isTrue);
    expect(await guestSock.waitUntilConnected(), isTrue);

    // a bad token is refused
    final badSock = SocketService()..connect('garbage', username: 'x');
    expect(await badSock.waitUntilConnected(timeout: const Duration(seconds: 3)), isFalse);
    badSock.disconnect();

    // ---- host creates a lobby (REST) and opens the live room (STOMP)
    ApiClient.token = hostAuth.token;
    final lobby = ApiClient.decode(
        await ApiClient.post('/api/lobby/create', query: {'hostUsername': hostName})) as Map;
    final code = '${lobby['gameCode']}';

    final hostSawGuest = Completer<Map<String, dynamic>>();
    hostSock.onRoomEvent = (e) {
      final players = (e['players'] as List?) ?? [];
      if (players.any((p) => p['username'] == guestName) && !hostSawGuest.isCompleted) {
        hostSawGuest.complete(e);
      }
    };
    hostSock.openRoom(code, 2);
    await Future.delayed(const Duration(milliseconds: 300));

    final guestJoined = Completer<Map<String, dynamic>>();
    guestSock.onRoomEvent = (e) {
      if (!guestJoined.isCompleted) guestJoined.complete(e);
    };
    guestSock.joinRoom(code.toLowerCase());
    final joined = await waitFor(guestJoined, 'guest join reply');
    expect(joined['event'], 'STATE');
    expect(joined['host'], hostName);
    final me = (joined['players'] as List).firstWhere((p) => p['username'] == guestName);
    expect(me['slot'], 2);
    await waitFor(hostSawGuest, 'host room update');

    // ---- signaling by USERNAME, with explicit type and ICE fields
    final offer = Completer<List<String>>();
    guestSock.onSdpSignal = (from, type, sdp) => offer.complete([from, type, sdp]);
    hostSock.sendSdpSignal(guestName, 'offer', 'v=0 fake-offer');
    expect(await waitFor(offer, 'offer'), [hostName, 'offer', 'v=0 fake-offer']);

    final ice = Completer<List<Object?>>();
    hostSock.onIceCandidate = (from, c, mid, idx) => ice.complete([from, c, mid, idx]);
    guestSock.sendIceCandidate(hostName, 'candidate:1 1 udp 1 10.0.0.2 5000 typ host', '0', 0);
    expect(await waitFor(ice, 'ice'), [guestName, 'candidate:1 1 udp 1 10.0.0.2 5000 typ host', '0', 0]);

    // ---- chat: live delivery carries the sender, history is persisted
    final hostChat = ChatService()..attach(hostName, hostSock);
    final guestChat = ChatService()..attach(guestName, guestSock);
    final got = Completer<void>();
    hostChat.addListener(() {
      if (hostChat.getConversation(guestName).any((m) => m.text == 'gg' && !m.isMe) && !got.isCompleted) {
        got.complete();
      }
    });
    guestChat.sendMessage(hostName, 'gg');
    await waitFor(got, 'chat delivery');

    final history = ApiClient.decode(await ApiClient.get(
        '/api/chat/$guestName', {'loggedInUsername': hostName})) as List;
    expect(history.last['content'], 'gg');
    expect(history.last['senderUsername'], guestName);

    // ---- guest leaves: host is told
    final left = Completer<void>();
    hostSock.onRoomEvent = (e) {
      if ((e['players'] as List).length == 1 && !left.isCompleted) left.complete();
    };
    guestSock.leaveRoom();
    await waitFor(left, 'leave');

    hostSock.disconnect();
    guestSock.disconnect();
  }, skip: host == null ? 'set SYNCD_E2E_HOST=host:port to run against a live backend' : false);
}
