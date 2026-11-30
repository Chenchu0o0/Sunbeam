import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dsh_sunlit/app.dart';
import 'package:dsh_sunlit/data/account_service.dart';

void main() {
  testWidgets('Dsh Sunlit renders DeepSeek Harness workspace',
      (WidgetTester tester) async {
    final accountService = AccountService.instance;
    await accountService.initialize(secretStore: MemorySecretStore());

    await tester.pumpWidget(
      ChangeNotifierProvider<AccountService>.value(
        value: accountService,
        child: const DshSunlitApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('探索未至之境'), findsOneWidget);
  });
}
