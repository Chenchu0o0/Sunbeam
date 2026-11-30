import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'pages/chat/chat_page.dart';
import 'pages/hosts/hosts_page.dart';
import 'pages/onboarding/login_page.dart';
import 'pages/onboarding/qr_pairing_page.dart';
import 'pages/sessions/session_page.dart';
import 'theme/dsh_theme.dart';

class DshSunlitApp extends StatefulWidget {
  final bool initialLoggedIn;

  const DshSunlitApp({super.key, this.initialLoggedIn = false});

  @override
  State<DshSunlitApp> createState() => _DshSunlitAppState();
}

class _DshSunlitAppState extends State<DshSunlitApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = GoRouter(
      initialLocation: widget.initialLoggedIn ? '/hosts' : '/login',
      routes: [
        GoRoute(
          path: '/login',
          builder: (context, state) => const LoginPage(),
        ),
        GoRoute(
          path: '/qr-pairing',
          builder: (context, state) => const QrPairingPage(),
        ),
        GoRoute(
          path: '/hosts',
          builder: (context, state) => const HostsPage(),
        ),
        GoRoute(
          path: '/sessions/:hostId',
          builder: (context, state) {
            final hostId = state.pathParameters['hostId']!;
            final extra = state.extra as Map<String, Object?>?;
            final hostName = (extra?['hostName'] as String?) ?? '远程主机';
            return SessionPage(hostId: hostId, hostName: hostName);
          },
        ),
        GoRoute(
          path: '/chat/:hostId/:sessionId',
          builder: (context, state) {
            final hostId = state.pathParameters['hostId']!;
            final sessionId = state.pathParameters['sessionId']!;
            final extra = state.extra as Map<String, Object?>?;
            final hostName = (extra?['hostName'] as String?) ?? '远程主机';
            final initialTitle = extra?['title'] as String?;
            return ChatPage(
              hostId: hostId,
              hostName: hostName,
              sessionId: sessionId,
              initialTitle: initialTitle,
            );
          },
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
      title: 'Dsh Sunlit',
      debugShowCheckedModeBanner: false,
      theme: DshTheme.darkTheme,
      routerConfig: _router,
    );
  }
}
