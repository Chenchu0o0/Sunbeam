import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dsh_sunlit/app.dart';
import 'package:dsh_sunlit/data/account_service.dart';
import 'package:dsh_sunlit/data/theme_controller.dart';

void main() {
  testWidgets('Dsh Sunlit renders DeepSeek Harness workspace',
      (WidgetTester tester) async {
    final store = MemorySecretStore();
    final accountService = AccountService.instance;
    final themeController = ThemeController.instance;
    await accountService.initialize(secretStore: store);
    await themeController.initialize(secretStore: store);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountService>.value(value: accountService),
          ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ],
        child: const DshSunlitApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('探索未至之境'), findsOneWidget);
  });
}
