import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'pages/chat/chat_page.dart';
import 'pages/onboarding/qr_pairing_page.dart';
import 'pages/settings/settings_page.dart';
import 'pages/web/desktop_web_page.dart';
import 'theme/dsh_theme.dart';

class DshSunlitApp extends StatefulWidget {
  const DshSunlitApp({super.key});

  @override
  State<DshSunlitApp> createState() => _DshSunlitAppState();
}

class _DshSunlitAppState extends State<DshSunlitApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) {
            final extra = state.extra as Map<String, Object?>?;
            return ChatPage(
              initialSessionId: extra?['sessionId'] as String?,
              initialTitle: extra?['title'] as String?,
            );
          },
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) {
            final tabParam = state.uri.queryParameters['tab'];
            final tab = int.tryParse(tabParam ?? '') ?? 0;
            return SettingsPage(initialTab: tab);
          },
        ),
        GoRoute(
          path: '/qr-pairing',
          builder: (context, state) => const QrPairingPage(),
        ),
        GoRoute(
          path: '/desktop-web',
          builder: (context, state) => const DesktopWebPage(),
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
    return MaterialApp.router(
      title: 'DeepSeek Harness',
      debugShowCheckedModeBanner: false,
      theme: DshTheme.lightTheme,
      routerConfig: _router,
    );
  }
}
