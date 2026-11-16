import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_settings.dart';
import 'activity_service.dart';
import 'auth_service.dart';
import 'chat_service.dart';
import 'friend_service.dart';
import 'game_service.dart';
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

  socket.connect(auth.token!, username: username);
  context.read<FriendService>().attach(username);
  context.read<ChatService>().attach(username, socket);
  context.read<ActivityService>().attach(username);
  context.read<GameService>().attach(username);

  socket.onInvite = (invite) {
    if (!AppSettings.inviteAlerts) return; // turned off in Settings
    final from = '${invite['fromUser']}';
    final code = '${invite['gameCode']}';
    appMessengerKey.currentState?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 15),
      content: Text('$from invited you to game $code'),
      action: SnackBarAction(label: 'JOIN', onPressed: () => openInvitedGame?.call(code)),
    ));
  };
}

/// Clears everything on logout.
Future<void> endSession(BuildContext context) async {
  context.read<SocketService>().disconnect();
  context.read<ChatService>().detach();
  context.read<GameService>().detach();
  await context.read<AuthService>().logout();
}
