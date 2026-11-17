// End-to-end check of the screens' services (library, squads, squad chat,
// profile, feedback) against a RUNNING backend. Same setup as
// realtime_e2e_test.dart; skipped when SYNCD_E2E_HOST is not set.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_sync_d/config/app_config.dart';
import 'package:frontend_sync_d/models/game_model.dart';
import 'package:frontend_sync_d/services/api_client.dart';
import 'package:frontend_sync_d/services/api_log.dart';
import 'package:frontend_sync_d/services/auth_service.dart';
import 'package:frontend_sync_d/services/chat_service.dart';
import 'package:frontend_sync_d/services/feedback_service.dart';
import 'package:frontend_sync_d/services/friend_service.dart';
import 'package:frontend_sync_d/services/game_service.dart';
import 'package:frontend_sync_d/services/socket_service.dart';

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 80; i++) {
    if (ok()) return;
    await Future.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException(what);
}

void main() {
  final host = Platform.environment['SYNCD_E2E_HOST'];

  test('library, squads + squad chat, profile, feedback', () async {
    AppConfig.serverHost = host!;
    final s = Random().nextInt(1 << 30).toString();
    final a = 'a$s', b = 'b$s';
    final aAuth = AuthService(), bAuth = AuthService();
    expect(await aAuth.register(a, 'secret123'), isNull);
    expect(await bAuth.register(b, 'secret123'), isNull);
    expect(await bAuth.login(b, 'secret123'), isNull);
    expect(await aAuth.login(a, 'secret123'), isNull); // ApiClient.token = a

    // ---- library (phone scan is Android-only, so it is empty here)
    final games = GameService()..attach(a);
    await until(() => games.scanned && !games.loading, 'library load');
    expect(games.library, isEmpty);
    expect(await games.add(const Game(packageName: 'com.jindoblu.players1234', name: '1 2 3 4 Player Games')), isNull);
    await games.loadLibrary();
    expect(games.library.single.name, '1 2 3 4 Player Games');
    expect(games.library.single.installed, isFalse); // not on this "phone"
    expect(await games.remove('com.jindoblu.players1234'), isNull);
    await games.loadLibrary();
    expect(games.library, isEmpty);

    // ---- friends + squad
    final aFriends = FriendService()..attach(a);
    expect(await aFriends.sendFriendRequest(b), isNull);
    ApiClient.token = bAuth.token;
    final bFriends = FriendService()..attach(b);
    await until(() => bFriends.friendRequests.isNotEmpty, 'friend request');
    await bFriends.acceptRequest(bFriends.friendRequests.first);

    ApiClient.token = aAuth.token;
    await aFriends.refresh();
    expect(aFriends.friends.map((f) => f.name), [b]);
    expect(await aFriends.createSquad('Crew', [b]), isNull);
    final squad = aFriends.squads.single;
    expect(squad.memberNames, [a, b]);

    // ---- squad chat over STOMP
    final aSock = SocketService()..connect(aAuth.token!, username: a);
    final bSock = SocketService()..connect(bAuth.token!, username: b);
    expect(await aSock.waitUntilConnected(), isTrue);
    expect(await bSock.waitUntilConnected(), isTrue);
    await Future.delayed(const Duration(milliseconds: 300));
    final aChat = ChatService()..attach(a, aSock);
    final bChat = ChatService()..attach(b, bSock);
    final chatId = ChatService.squadChatId(squad.id);
    aChat.sendMessage(chatId, 'ready?');
    await until(() => bChat.getConversation(chatId).any((m) => m.text == 'ready?'), 'squad message');
    expect(bChat.getConversation(chatId).first.senderName, a);

    // ---- profile icon + password
    expect(await aFriends.updateAvatar('🐉'), isNull);
    ApiClient.token = bAuth.token;
    await bFriends.refresh();
    await until(() => bFriends.friends.first.avatar == '🐉', 'friend avatar');
    ApiClient.token = aAuth.token;
    expect(await aFriends.changePassword('wrong', 'newsecret'), isNotNull);
    expect(await aFriends.changePassword('secret123', 'newsecret'), isNull);
    expect(await AuthService().login(a, 'newsecret'), isNull);

    // ---- feedback + bug report
    expect(await FeedbackService.send(kind: 'FEEDBACK', rating: 5, message: 'works'), isNull);
    expect(await FeedbackService.send(kind: 'BUG', subject: 'x', message: 'y'), isNull);
    expect(await FeedbackService.send(kind: 'FEEDBACK', rating: 9), isNotNull);

    // ---- leave squad
    expect(await aFriends.disbandSquad(squad.id), isNull);
    expect(aFriends.squads, isEmpty);

    // ---- health, invites, call log (API CHECK screen)
    expect((ApiClient.decode(await ApiClient.get('/api/health')) as Map)['database'], 'ok');
    expect(ApiClient.decode(await ApiClient.get('/api/invites')), isA<List>());
    expect(ApiLog.instance.entries.any((e) => e.label == 'GET /api/health' && e.status == 200), isTrue);
    expect(ApiLog.instance.entries.any((e) => e.kind == 'WS' && e.label.startsWith('CONNECTED')), isTrue);

    aSock.disconnect();
    bSock.disconnect();
    aFriends.dispose();
    bFriends.dispose();
  }, skip: host == null ? 'set SYNCD_E2E_HOST=host:port to run against a live backend' : false);
}
