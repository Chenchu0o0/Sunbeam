import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'data/account_service.dart';
import 'data/theme_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final accountService = AccountService.instance;
  final themeController = ThemeController.instance;
  await Future.wait([
    accountService.initialize(),
    themeController.initialize(),
  ]);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountService>.value(value: accountService),
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
      ],
      child: const DshSunlitApp(),
    ),
  );
}
