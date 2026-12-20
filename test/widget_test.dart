import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sunbeam/app.dart';
import 'package:sunbeam/data/draft_history_store.dart';
import 'package:sunbeam/data/host_manager.dart';
import 'package:sunbeam/data/secret_store.dart';
import 'package:sunbeam/data/theme_controller.dart';
import 'package:sunbeam/data/voice_input_service.dart';

void main() {
  testWidgets('Sunbeam renders disconnected home screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = MemorySecretStore();
    final manager = HostManager.instance;
    final theme = ThemeController.instance;
    final drafts = DraftHistoryStore.instance;
    final voice = VoiceInputService.instance;

    await manager.initialize(secretStore: store, startDiscovery: false);
    await theme.initialize(secretStore: store);
    await drafts.initialize();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<HostManager>.value(value: manager),
          ChangeNotifierProvider<ThemeController>.value(value: theme),
          ChangeNotifierProvider<DraftHistoryStore>.value(value: drafts),
          ChangeNotifierProvider<VoiceInputService>.value(value: voice),
        ],
        child: const SunbeamApp(),
      ),
    );
    await tester.pump();
    expect(find.text('Sunbeam 晴束'), findsOneWidget);
    expect(find.text('发现或配对电脑'), findsOneWidget);
  });
}
