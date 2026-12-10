import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zabka_wallet/main.dart';
import 'package:zabka_wallet/services/backup_service.dart';
import 'package:zabka_wallet/services/settings_service.dart';
import 'package:zabka_wallet/state/wallet_controller.dart';

import 'in_memory_wallet_repository.dart';

void main() {
  testWidgets('ZabkaWalletApp renders home navigation and summary',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsService(prefs);
    final db = InMemoryWalletRepository();
    final backup = BackupService(db: db, settings: settings);
    final controller = WalletController(
      db: db,
      settings: settings,
      backupService: backup,
    );
    await controller.initialize();

    await tester.pumpWidget(ZabkaWalletApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Zielony Portfel'), findsOneWidget);
    expect(find.text('Dobierz karty'), findsOneWidget);
    expect(find.text('Karty'), findsOneWidget);
    expect(find.text('Kody'), findsOneWidget);
    expect(find.text('Kasa'), findsAtLeastNWidgets(1));
    expect(find.text('Ustawienia'), findsOneWidget);

    controller.dispose();
  });
}
