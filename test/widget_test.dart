import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:frontend_sync_d/main.dart';
import 'package:frontend_sync_d/screens/my_games_screen.dart';
import 'package:frontend_sync_d/screens/game_selection_screen.dart';
import 'package:frontend_sync_d/screens/settings_screen.dart';
import 'package:frontend_sync_d/screens/feedback_screen.dart';
import 'package:frontend_sync_d/services/session.dart';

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
  }.entries) {
    testWidgets('${entry.key} screen renders without a phone or server', (tester) async {
      await tester.pumpWidget(buildApp());
      appNavigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => entry.value()));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}
