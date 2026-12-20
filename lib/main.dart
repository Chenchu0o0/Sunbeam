import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'data/draft_history_store.dart';
import 'data/host_manager.dart';
import 'data/theme_controller.dart';
import 'data/voice_input_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final hostManager = HostManager.instance;
  final themeController = ThemeController.instance;
  final draftStore = DraftHistoryStore.instance;
  final voiceService = VoiceInputService.instance;

  await Future.wait([
    hostManager.initialize(),
    themeController.initialize(),
    draftStore.initialize(),
  ]);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<HostManager>.value(value: hostManager),
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ChangeNotifierProvider<DraftHistoryStore>.value(value: draftStore),
        ChangeNotifierProvider<VoiceInputService>.value(value: voiceService),
      ],
      child: const SunbeamApp(),
    ),
  );
}
