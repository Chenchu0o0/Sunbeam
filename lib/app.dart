import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'data/theme_controller.dart';
import 'pages/onboarding/pairing_page.dart';
import 'pages/settings/settings_page.dart';
import 'pages/workspace/workspace_page.dart';
import 'theme/sunbeam_theme.dart';

class SunbeamApp extends StatefulWidget {
  const SunbeamApp({super.key});

  @override
  State<SunbeamApp> createState() => _SunbeamAppState();
}

class _SunbeamAppState extends State<SunbeamApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const WorkspacePage(),
        ),
        GoRoute(
          path: '/pairing',
          builder: (context, state) => const PairingPage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeController = context.watch<ThemeController>();
    return MaterialApp.router(
      title: 'Sunbeam',
      debugShowCheckedModeBanner: false,
      theme: SunbeamTheme.lightTheme,
      darkTheme: SunbeamTheme.darkTheme,
      themeMode: themeController.themeMode,
      routerConfig: _router,
    );
  }
}
