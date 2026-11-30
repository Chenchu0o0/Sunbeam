import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'data/account_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final accountService = AccountService.instance;
  await accountService.initialize();

  runApp(
    ChangeNotifierProvider<AccountService>.value(
      value: accountService,
      child: DshSunlitApp(initialLoggedIn: accountService.isLoggedIn),
    ),
  );
}
