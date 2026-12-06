import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:frontend_sync_d/main.dart';
import 'package:frontend_sync_d/screens/my_games_screen.dart';
import 'package:frontend_sync_d/screens/game_selection_screen.dart';
import 'package:frontend_sync_d/screens/settings_screen.dart';
import 'package:frontend_sync_d/screens/feedback_screen.dart';
import 'package:frontend_sync_d/services/session.dart';
import 'package:frontend_sync_d/screens/api_check_screen.dart';
import 'package:frontend_sync_d/screens/friends_management_screen.dart';
import 'package:frontend_sync_d/screens/friend_detail_screen.dart';
import 'package:frontend_sync_d/screens/join_screen.dart';

void main() {
  testWidgets('App boots to the login screen when logged out', (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pump(const Duration(seconds: 3)); // splash delay
    await tester.pump(const Duration(seconds: 1)); // route transition
    expect(find.text("PRESS START"), findsOneWidget);
  });

  for (final entry in <String, Widget Function()>{
    'Library': () => const MyGamesScreen(),
    'Pick game': () => const GameSelectionScreen(),
    'Settings': () => const SettingsScreen(),
    'Feedback': () => const FeedbackScreen(),
    'API check': () => const ApiCheckScreen(),
    'Inbox': () => const FriendsManagementScreen(),
    'Join': () => const JoinScreen(),
  }.entries) {
    testWidgets('${entry.key} screen renders without a phone or server', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(seconds: 4)); // let the splash screen finish first
      appNavigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => entry.value()));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Chat keeps what you type across rebuilds', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pump(const Duration(seconds: 4)); // let the splash screen finish first
    appNavigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const FriendDetailScreen(friendName: 'bob')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), 'hello there');
    // Simulate the keyboard opening (MediaQuery change -> rebuild).
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(find.text('hello there'), findsOneWidget);
    tester.view.resetViewInsets();
    // Not connected in tests: SEND keeps the text and explains why.
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('hello there'), findsOneWidget);
    expect(find.textContaining('Not connected'), findsOneWidget);
  });
}
