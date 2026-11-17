import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../screens/friend_detail_screen.dart';
import '../screens/friends_management_screen.dart';
import 'activity_service.dart';
import 'auth_service.dart';
import 'chat_service.dart';
import 'friend_service.dart';
import 'game_service.dart';
import 'notification_center.dart';
import 'socket_service.dart';

/// Global keys so a game invite can pop up on whatever screen is open.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Set by main.dart: opens the guest screen for an invite's game code.
void Function(String gameCode)? openInvitedGame;

/// Wires every service to the logged-in user. Called right after login.
void startSession(BuildContext context) {
  final auth = context.read<AuthService>();
  final username = auth.username!;
  final socket = context.read<SocketService>();
  final friends = context.read<FriendService>();
  final chat = context.read<ChatService>();
  final center = context.read<NotificationCenter>();

  socket.connect(auth.token!, username: username);
  friends.attach(username);
  chat.attach(username, socket);
  context.read<ActivityService>().attach(username);
  context.read<GameService>().attach(username);

  // Invites, messages and friend requests -> banners / phone notifications.
  center.attach();
  socket.onInvite = center.onInvite;
  chat.onNewMessage = (key, from, text) {
    String? squadName;
    if (key.startsWith(ChatService.squadPrefix)) {
      squadName = friends.squadById(key.substring(ChatService.squadPrefix.length))?.name ?? 'your squad';
    }
    center.onMessage(key, from, text, title: squadName);
  };
  friends.onNewRequests = center.onFriendRequests;
}

/// Opens the screen a notification / banner points at:
/// `invite:<code>`, `chat:<username or squad:id>` or `inbox`.
void openNotificationPayload(String payload) {
  final nav = appNavigatorKey.currentState;
  final ctx = appNavigatorKey.currentContext;
  if (nav == null || ctx == null) return;
  if (payload.startsWith('invite:')) {
    final code = payload.substring('invite:'.length);
    ctx.read<NotificationCenter>().dismissInvite(code);
    openInvitedGame?.call(code);
  } else if (payload.startsWith('chat:')) {
    final key = payload.substring('chat:'.length);
    final isSquad = key.startsWith(ChatService.squadPrefix);
    final name = isSquad
        ? ctx.read<FriendService>().squadById(key.substring(ChatService.squadPrefix.length))?.name ?? 'Squad'
        : key;
    nav.push(MaterialPageRoute(builder: (_) => FriendDetailScreen(friendName: name, chatId: key, isSquad: isSquad)));
  } else if (payload == 'inbox') {
    nav.push(MaterialPageRoute(builder: (_) => const FriendsManagementScreen()));
  }
}

/// Clears everything on logout.
Future<void> endSession(BuildContext context) async {
  context.read<SocketService>().disconnect();
  context.read<ChatService>().detach();
  context.read<GameService>().detach();
  context.read<NotificationCenter>().detach();
  context.read<FriendService>().onNewRequests = null;
  await context.read<AuthService>().logout();
}
