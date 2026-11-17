import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'theme.dart';

// Screens
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/host_screen.dart';
import 'screens/join_screen.dart';
import 'screens/friend_detail_screen.dart';
import 'screens/activity_screen.dart';
import 'screens/my_games_screen.dart';
import 'screens/controller_screen.dart';

// Services
import 'services/friend_service.dart';
import 'services/chat_service.dart';
import 'services/activity_service.dart';
import 'services/game_service.dart';
import 'services/notification_center.dart';
import 'services/api_log.dart';
import 'services/auth_service.dart';
import 'services/socket_service.dart';
import 'services/session.dart';
import 'config/app_config.dart';
import 'config/app_settings.dart';
import 'screens/guest_lobby_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load(); // server address saved from the login screen
  await AppSettings.load(); // Settings screen toggles
  openInvitedGame = (code) => appNavigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => GuestLobbyScreen(lobbyCode: code)),
      );
  runApp(buildApp());
}

/// All app-wide services + the app. Also used by the widget smoke test.
Widget buildApp() {
  return MultiProvider(
      providers: [
        // 1. Theme State
        ChangeNotifierProvider(create: (_) => ThemeProvider()),

        // 2. Data Services
        ChangeNotifierProvider(create: (_) => AuthService()), // Auth
        ChangeNotifierProvider(create: (_) => FriendService()),
        ChangeNotifierProvider(create: (_) => ChatService()),
        ChangeNotifierProvider(create: (_) => ActivityService()),
        ChangeNotifierProvider(create: (_) => GameService()),
        ChangeNotifierProvider(create: (_) => NotificationCenter()..onOpenPayload = openNotificationPayload),
        ChangeNotifierProvider<ApiLog>.value(value: ApiLog.instance),

        // 3. Backend Services (This fixes the "Unused Import" AND the "Red Screen")
        ChangeNotifierProvider(create: (_) => SocketService()),
      ],
      child: const SyncApp(),
    );
}

class SyncApp extends StatelessWidget {
  const SyncApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return MaterialApp(
      title: "Sync'd",
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appMessengerKey,

      // --- THEME SETUP ---
      themeMode: themeProvider.themeMode,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,

      // --- ROUTING ---
      initialRoute: '/',

      // Handle routes with arguments (like Chat)
      onGenerateRoute: (settings) {
        if (settings.name == '/chat') {
          final args = settings.arguments;
          if (args is String) {
            return MaterialPageRoute(
                builder: (_) => FriendDetailScreen(friendName: args)
            );
          } else if (args is Map) {
            return MaterialPageRoute(
                builder: (_) => FriendDetailScreen(
                    friendName: args['name'],
                    isSquad: args['isSquad'] ?? false,
                    chatId: args['chatId'] as String?,
                )
            );
          }
        }
        return null;
      },

      // Static Routes
      routes: {
        '/': (context) => const SplashScreen(),
        '/login': (context) => const LoginScreen(),
        '/home': (context) => const HomeScreen(),
        '/host': (context) => const HostScreen(),
        '/join': (context) => const JoinScreen(),
        '/activity': (context) => const ActivityScreen(),
        '/games': (context) => const MyGamesScreen(),
        // Ensure gameCode is passed or defaulted if accessed via route name
        '/controller': (context) => const ControllerScreen(gameCode: "DEMO"),
      },
    );
  }
}