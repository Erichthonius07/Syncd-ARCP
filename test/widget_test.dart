import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_sync_d/main.dart';

void main() {
  testWidgets('App boots to the login screen when logged out', (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pump(const Duration(seconds: 3)); // splash delay
    await tester.pump(const Duration(seconds: 1)); // route transition
    expect(find.text("PRESS START"), findsOneWidget);
  });
}
