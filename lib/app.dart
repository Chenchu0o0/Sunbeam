import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'data/account_service.dart';
import 'data/theme_controller.dart';
import 'pages/chat/chat_page.dart';
import 'pages/onboarding/qr_pairing_page.dart';
import 'pages/settings/settings_page.dart';
import 'theme/dsh_theme.dart';

class DshSunlitApp extends StatefulWidget {
  const DshSunlitApp({super.key});

  @override
  State<DshSunlitApp> createState() => _DshSunlitAppState();
}

class _DshSunlitAppState extends State<DshSunlitApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
          builder: (context, state) {
            final extra = state.extra as Map<String, Object?>?;
            return QrPairingPage(
              initialManualCode: extra?['manualCode'] as String?,
            );
          },
        ),
      ],
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final account = AccountService.instance;
    if (state == AppLifecycleState.resumed) {
      account.setForeground(true);
      if (account.isLoggedIn &&
          account.activeClient == null &&
          !account.hasPendingDesiredHost) {
        unawaited(account.tryAutoReconnect());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      account.setForeground(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeController = context.watch<ThemeController>();

    return MaterialApp.router(
      title: 'Dsh Sunlit',
      debugShowCheckedModeBanner: false,
      theme: DshTheme.lightTheme,
      darkTheme: DshTheme.darkTheme,
      themeMode: themeController.themeMode,
      routerConfig: _router,
    );
  }
}
