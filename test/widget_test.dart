import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zabka_wallet/data/promo_product_catalog.dart';
import 'package:zabka_wallet/main.dart';
import 'package:zabka_wallet/models/gift_card.dart';
import 'package:zabka_wallet/models/promo_code.dart';
import 'package:zabka_wallet/services/backup_service.dart';
import 'package:zabka_wallet/services/card_optimizer.dart';
import 'package:zabka_wallet/services/settings_service.dart';
import 'package:zabka_wallet/state/wallet_controller.dart';
import 'package:zabka_wallet/ui/screens/card_detail_screen.dart';
import 'package:zabka_wallet/ui/screens/checkout_screen.dart';
import 'package:zabka_wallet/ui/screens/payment_planner_screen.dart';
import 'package:zabka_wallet/ui/screens/promo_codes_screen.dart';
import 'package:zabka_wallet/ui/screens/settings_screen.dart';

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

  testWidgets('CardsScreen collapses/expands categories, AppBar search and persists state',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    await controller.addOrUpdateManualCard(
      cardNumber: '6012000000001111',
      pin: '1111',
      productScope: '7Days',
      balanceGrosze: 2000,
    );
    await controller.addOrUpdateManualCard(
      cardNumber: '6012000000002222',
      pin: '2222',
      productScope: 'Gamingcards',
      balanceGrosze: 3000,
    );

    await tester.pumpWidget(ZabkaWalletApp(controller: controller));
    await tester.pumpAndSettle();

    // Both masked card numbers are initially visible.
    expect(find.textContaining('•••• 1111'), findsOneWidget);
    expect(find.textContaining('•••• 2222'), findsOneWidget);

    // Tap the 7Days category header to collapse it.
    final sevenDaysLabel = PromoCatalogId.sevenDaysGaming.shortLabel;
    await tester.tap(find.textContaining('$sevenDaysLabel (1)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('•••• 1111'), findsNothing);
    expect(find.textContaining('•••• 2222'), findsOneWidget);
    expect(controller.isGroupCollapsed(sevenDaysLabel), isTrue);

    // Collapse all button hides the remaining category too.
    await tester.tap(find.text('Schowaj wszystkie'));
    await tester.pumpAndSettle();
    expect(find.textContaining('•••• 2222'), findsNothing);
    expect(find.text('Pokaż wszystkie'), findsOneWidget);

    // Open collapsible AppBar search — search temporarily reveals matching cards.
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1111');
    await tester.pumpAndSettle();
    expect(find.textContaining('•••• 1111'), findsOneWidget);

    // Closing search restores collapsed state.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.textContaining('•••• 1111'), findsNothing);

    // Contextual empty state for "Do odświeżenia" filter.
    await tester.tap(find.text('Do odświeżenia'));
    await tester.pumpAndSettle();
    expect(find.text('Wszystkie salda są aktualne'), findsOneWidget);

    // Persisted in SettingsService across a new controller instance.
    final controller2 = WalletController(
      db: db,
      settings: settings,
      backupService: backup,
    );
    expect(controller2.isGroupCollapsed(sevenDaysLabel), isTrue);
    controller2.dispose();
    controller.dispose();
  });

  testWidgets('PaymentPlannerScreen optimizes 2 consecutive transactions & remembers count',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    for (var i = 1; i <= 3; i++) {
      await controller.addOrUpdateManualCard(
        cardNumber: '601200000000000$i',
        pin: '1234',
        productScope: '7Days',
        balanceGrosze: 2000,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: PaymentPlannerScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to 2 consecutive purchases (also persisted in settings!)
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(controller.plannerTransactionCount, 2);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));

    await tester.enterText(fields.at(0), '30');
    await tester.enterText(fields.at(1), '30');
    await tester.pumpAndSettle();

    // Scroll down to verify full plan card
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.text('NAJLEPSZY WYBÓR'), findsOneWidget);
    expect(find.text('Zeruje 3 karty!'), findsOneWidget);
    expect(find.text('↻ Ponowne użycie karty'), findsOneWidget);
    expect(find.text('ta sama karta'), findsAtLeastNWidgets(1));

    controller.dispose();
  });

  testWidgets('CardsScreen shows expiring banner, sort menu, bulk selection & Z Fold wide grid',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1800);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    await controller.addOrUpdateManualCard(
      cardNumber: '6012000000001111',
      pin: '1111',
      productScope: '7Days',
      balanceGrosze: 2000,
      expiresAt: DateTime.now().add(const Duration(days: 4)),
    );
    await controller.addOrUpdateManualCard(
      cardNumber: '6012000000002222',
      pin: '2222',
      productScope: '7Days',
      balanceGrosze: 500,
      expiresAt: DateTime.now().add(const Duration(days: 60)),
    );

    await tester.pumpWidget(ZabkaWalletApp(controller: controller));
    await tester.pumpAndSettle();

    // Expiring soon banner is visible with 1 card (20,00 zł)
    expect(
      find.textContaining('Wygasają wkrótce: 1 karta (20,00 zł)'),
      findsOneWidget,
    );

    // Sort menu switches sort mode
    await tester.tap(find.textContaining('Sortuj:'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saldo rosnąco (końcówki)'));
    await tester.pumpAndSettle();
    expect(controller.sortMode, CardSortMode.balanceAsc);
    expect(find.text('Sortuj: Saldo ↑'), findsOneWidget);

    // Long press enters bulk selection mode and shows bottom action bar
    await tester.longPress(find.textContaining('•••• 1111'));
    await tester.pumpAndSettle();
    expect(find.text('Zaznaczono: 1'), findsOneWidget);
    expect(find.text('Archiwizuj'), findsOneWidget);

    await tester.tap(find.text('Archiwizuj'));
    await tester.pumpAndSettle();
    expect(controller.activeCards.length, 1);

    controller.dispose();
  });

  testWidgets('CheckoutScreen deducts planned step balance immediately with Undo and supports barcode zoom',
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

    final card = await controller.addOrUpdateManualCard(
      cardNumber: '6012000000003333',
      pin: '3333',
      productScope: 'Gamingcards',
      balanceGrosze: 3000,
    );

    final step = CardSpendStep(
      card: card,
      amountUsedGrosze: 2000,
      remainingAfterGrosze: 1000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutScreen(
          controller: controller,
          initialCards: [card],
          plannedSteps: [step],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap barcode directly to verify fullscreen zoom modal opens cleanly (without visible icon)
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    await tester.tap(find.byType(BarcodeWidget));
    await tester.pumpAndSettle();
    expect(find.text('Dotknij dowolne miejsce, aby wrócić'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Użyto (→ 10,00 zł)'));
    await tester.pumpAndSettle();

    final afterUse = controller.cards.firstWhere((c) => c.id == card.id);
    expect(afterUse.balanceGrosze, 1000);
    expect(afterUse.balanceIsEstimated, isTrue);
    expect(afterUse.needsRefresh, isTrue);

    // Tap Undo in SnackBar
    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();

    final afterUndo = controller.cards.firstWhere((c) => c.id == card.id);
    expect(afterUndo.balanceGrosze, 3000);
    expect(afterUndo.balanceIsEstimated, isFalse);

    controller.dispose();
  });

  testWidgets('CheckoutScreen step strip auto-scrolls to follow active card past #15',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    for (var i = 1; i <= 20; i++) {
      await controller.addOrUpdateManualCard(
        cardNumber: '601200000000${i.toString().padLeft(4, '0')}',
        pin: '1234',
        productScope: '7Days',
        balanceGrosze: 2000,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutScreen(
          controller: controller,
          initialCards: controller.activeCards,
          initialCardId: controller.activeCards[17].id, // card #18
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Card #18 pill should be scrolled into the visible viewport (< 360 logical width)
    final pill18 = find.text('18');
    expect(pill18, findsOneWidget);
    final rect18 = tester.getRect(pill18);
    expect(rect18.left, greaterThanOrEqualTo(0));
    expect(rect18.right, lessThanOrEqualTo(360));

    controller.dispose();
  });

  testWidgets('Dodaj kartę Mikołaj / Mondelez prefills 20 zł & 30.01.2027 and links 153-product catalog',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    // Open "+ Dodaj" menu -> "Dodaj kartę Żabka" -> select Mikołaj / Mondelez preset chip.
    await tester.tap(find.text('Dodaj'));
    await tester.pumpAndSettle();
    expect(find.text('Dodaj kartę Mikołaj / Mondelez'), findsNothing);

    await tester.tap(find.text('Dodaj kartę Żabka'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mikołaj / Mondelez (20 zł)'));
    await tester.pumpAndSettle();

    // Verify prefilled balance (20,00), expiry (30.01.2027), and scope.
    expect(find.text('20,00'), findsOneWidget);
    expect(find.text('30.01.2027'), findsOneWidget);
    expect(find.text('Mikołaj / Mondelez'), findsOneWidget);

    // Enter card number + 4-digit PIN and save.
    final formFields = find.byType(TextFormField);
    await tester.enterText(formFields.at(0), '6012999900001234');
    await tester.enterText(formFields.at(1), '4321');
    await tester.tap(find.text('Zapisz kartę'));
    await tester.pumpAndSettle();

    expect(controller.cards.length, 1);
    final saved = controller.cards.first;
    expect(saved.cardNumber, '6012999900001234');
    expect(saved.pin, '4321');
    expect(saved.balanceGrosze, 2000);
    expect(saved.expiresAt, DateTime(2027, 1, 30));
    expect(saved.promoCatalog, PromoCatalogId.mondelezMikolaj);
    expect(saved.needsRefresh, isFalse);

    // CardDetailScreen shows 153 eligible products + Regulamin akcji button.
    await tester.pumpWidget(
      MaterialApp(
        home: CardDetailScreen(
          controller: controller,
          cardId: saved.id!,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mikołaj / Mondelez (20 zł)'), findsAtLeastNWidgets(1));
    expect(find.text('Dozwolone produkty (153)'), findsOneWidget);
    expect(find.text('30.01.2027'), findsOneWidget);
    expect(find.text('Regulamin akcji'), findsOneWidget);

    controller.dispose();
  });

  test('GiftCard calendar-day expiry avoids time-of-day off-by-one bugs', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    GiftCard cardWithExpiry(DateTime exp) => GiftCard(
          cardNumber: '6012000000001234',
          pin: '1234',
          expiresAt: exp,
          createdAt: now,
          updatedAt: now,
        );

    final yesterday = cardWithExpiry(today.subtract(const Duration(days: 1)));
    expect(yesterday.daysUntilExpiry, -1);
    expect(yesterday.isExpired, isTrue);
    expect(yesterday.isExpiringSoon, isFalse);

    final expiresToday = cardWithExpiry(today);
    expect(expiresToday.daysUntilExpiry, 0);
    expect(expiresToday.isExpired, isFalse);
    expect(expiresToday.isExpiringSoon, isTrue);

    final in14Days = cardWithExpiry(today.add(const Duration(days: 14)));
    expect(in14Days.daysUntilExpiry, 14);
    expect(in14Days.isExpiringSoon, isTrue);

    final in15Days = cardWithExpiry(today.add(const Duration(days: 15)));
    expect(in15Days.daysUntilExpiry, 15);
    expect(in15Days.isExpiringSoon, isFalse);
  });

  testWidgets(
      'CheckoutScreen dynamic deck does not skip next card when first voucher is marked used',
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

    await controller.addVouchersBatch(
      codes: ['VOUCHER1', 'VOUCHER2', 'VOUCHER3'],
      promotionName: 'Pepsi Graj o Szamę',
      valueGrosze: 1000,
    );

    // Dynamic CheckoutScreen (no initialCards -> follows controller.activeCards).
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('VOUCHER1'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Oznacz bon jako zużyty'));
    await tester.pumpAndSettle();

    // Must land on VOUCHER2 (NOT skip to VOUCHER3!).
    expect(find.text('VOUCHER2'), findsAtLeastNWidgets(1));
    expect(find.text('Kasa (1/2)'), findsOneWidget);

    controller.dispose();
  });

  testWidgets(
      'CardDetailScreen supports editing gift card balance/expiry, clearing expiresAtRaw, and barcode zoom',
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

    final saved = await controller.addOrUpdateManualCard(
      cardNumber: '6012555566667777',
      pin: '1234',
      productScope: '7Days',
      balanceGrosze: 2000,
      expiresAt: DateTime(2027, 1, 30),
    );
    await db.updateGiftCardEditableFields(
      id: saved.id!,
      expiresAtRaw: '30.01.2027',
    );
    await controller.reloadAll();

    await tester.pumpWidget(
      MaterialApp(
        home: CardDetailScreen(controller: controller, cardId: saved.id!),
      ),
    );
    await tester.pumpAndSettle();

    // Tap barcode -> fullscreen zoom dialog opens.
    await tester.tap(find.byType(BarcodeWidget));
    await tester.pumpAndSettle();
    expect(find.text('Dotknij dowolne miejsce, aby wrócić'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Open Edit dialog -> update balance to 12,50 and clear expiry date.
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Saldo'),
      '12,50',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Ważna do'),
      '',
    );
    await tester.tap(find.text('Zapisz'));
    await tester.pumpAndSettle();

    final updated = controller.cards.firstWhere((c) => c.id == saved.id);
    expect(updated.balanceGrosze, 1250);
    expect(updated.expiresAt, isNull);
    expect(updated.expiresAtRaw, isNull);
    expect(find.text('12,50 zł'), findsOneWidget);

    controller.dispose();
  });

  testWidgets(
      'PromoCodesScreen supports search and delete confirmation; SettingsScreen confirms group delete & disconnects backup folder',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsService(prefs);
    await settings.setAutoBackupFolder(
      uri: 'content://test/backup',
      name: 'ZabkaBackups',
    );
    final db = InMemoryWalletRepository();
    final backup = BackupService(db: db, settings: settings);
    final controller = WalletController(
      db: db,
      settings: settings,
      backupService: backup,
    );
    await controller.initialize();

    await controller.addPromoCodesBulk(
      campaign: PromoCampaign.gamingZabka,
      rawText: 'ALPHA12345\nBRAVO67890',
    );
    await controller.addOrUpdateGroup('Weekend', 0xFF006837);

    // 1. PromoCodesScreen search filters list cleanly.
    await tester.pumpWidget(
      MaterialApp(home: PromoCodesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'BRAVO');
    await tester.pumpAndSettle();

    expect(find.text('BRAVO67890'), findsOneWidget);
    expect(find.text('ALPHA12345'), findsNothing);

    // 2. SettingsScreen exposes backup folder disconnect and confirms group delete.
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.link_off), findsOneWidget);
    await tester.tap(find.byIcon(Icons.link_off));
    await tester.pumpAndSettle();
    expect(settings.autoBackupFolderName, isNull);

    await tester.scrollUntilVisible(
      find.text('Weekend'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Usunąć grupę?'), findsOneWidget);
    await tester.tap(find.text('Usuń'));
    await tester.pumpAndSettle();
    expect(controller.groups, isEmpty);

    controller.dispose();
  });
}
