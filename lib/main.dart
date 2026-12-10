import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'services/backup_service.dart';
import 'services/settings_service.dart';
import 'state/wallet_controller.dart';
import 'ui/screens/home_shell.dart';
import 'ui/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = AppDatabase();
  final settings = await SettingsService.create();
  final backupService = BackupService(db: db, settings: settings);
  final controller = WalletController(
    db: db,
    settings: settings,
    backupService: backupService,
  );

  await controller.initialize();

  runApp(ZabkaWalletApp(controller: controller));
}

class ZabkaWalletApp extends StatelessWidget {
  const ZabkaWalletApp({super.key, required this.controller});

  final WalletController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Zielony Portfel',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: controller.themeMode,
          home: HomeShell(controller: controller),
        );
      },
    );
  }
}
