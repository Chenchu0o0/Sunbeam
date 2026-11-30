import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_sunlit/app.dart';

void main() {
  testWidgets('Dsh Sunlit renders login screen when logged out',
      (WidgetTester tester) async {
    await tester.pumpWidget(const DshSunlitApp(initialLoggedIn: false));
    await tester.pumpAndSettle();
    expect(find.text('Dsh Sunlit'), findsOneWidget);
  });
}
