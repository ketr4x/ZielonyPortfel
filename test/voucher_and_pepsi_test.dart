import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zabka_wallet/data/promo_product_catalog.dart';
import 'package:zabka_wallet/main.dart';
import 'package:zabka_wallet/models/gift_card.dart';
import 'package:zabka_wallet/models/promo_code.dart';
import 'package:zabka_wallet/services/backup_service.dart';
import 'package:zabka_wallet/services/card_optimizer.dart';
import 'package:zabka_wallet/services/pepsi_promo_api.dart';
import 'package:zabka_wallet/services/settings_service.dart';
import 'package:zabka_wallet/services/voucher_text_parser.dart';
import 'package:zabka_wallet/services/webview_scripts.dart';
import 'package:zabka_wallet/state/wallet_controller.dart';
import 'package:zabka_wallet/ui/screens/card_detail_screen.dart';
import 'package:zabka_wallet/ui/screens/checkout_screen.dart';
import 'package:zabka_wallet/ui/screens/promo_codes_screen.dart';

import 'in_memory_wallet_repository.dart';

void main() {
  group('VoucherTextParser', () {
    test('extracts code, value, expiry and promotion from Pepsi Joy email text',
        () {
      const sampleEmail = '''
Hej Bartosz!
Poniżej znajduje się Twoja nagroda - bon Żabka o wartości 10 zł*
Twój bon Żabka: 640IIC57
Bon jest ważny do 30.09.2027 r.
*Możesz go wykorzystać w Żabce na poniższe produkty:
80412801 PIZZA NA WYNOS MARGHERITA 410G NA CIE MW
80413011 ZAPIEKANKA PO ZBÓJU 230G NA CIEPŁO MW
Pozdrawiamy
Zespół Obsługi Loterii
Joy by PepsiCo
''';

      final parsed = VoucherTextParser.parse(sampleEmail);
      expect(parsed.looksLikeStructuredMessage, isTrue);
      expect(parsed.codes, ['640IIC57']);
      expect(parsed.valueGrosze, 1000);
      expect(parsed.expiresAt, DateTime(2027, 9, 30));
      expect(parsed.detectedPromotion, PromoCatalogId.pepsiGrajOSzame.title);
    });

    test('parses plain deduplicated alphanumeric voucher code list', () {
      final parsed = VoucherTextParser.parse('640iic57\nab12cd34, 640IIC57\n');
      expect(parsed.looksLikeStructuredMessage, isFalse);
      expect(parsed.codes, ['640IIC57', 'AB12CD34']);
    });

    test(
      'parses plain voucher codes separated by spaces, commas, semicolons and newlines',
      () {
        final spaceParsed = VoucherTextParser.parse(
          '640iic57 ab12cd34   999zzk11',
        );
        expect(spaceParsed.looksLikeStructuredMessage, isFalse);
        expect(spaceParsed.codes, ['640IIC57', 'AB12CD34', '999ZZK11']);

        final mixedParsed = VoucherTextParser.parse(
          '640iic57, ab12cd34 999zzk11\nx9y8-z7w6;640IIC57',
        );
        expect(mixedParsed.looksLikeStructuredMessage, isFalse);
        expect(
          mixedParsed.codes,
          ['640IIC57', 'AB12CD34', '999ZZK11', 'X9Y8Z7W6'],
        );
      },
    );

    test('extracts metadata from generic future voucher email', () {
      const sample = '''
Gratulacje! Twój bon Żabka o wartości 20 zł.
Kod bonu: X9Y8-Z7W6
Ważny do 31.12.2027
''';
      final parsed = VoucherTextParser.parse(sample);
      expect(parsed.codes, ['X9Y8Z7W6']);
      expect(parsed.valueGrosze, 2000);
      expect(parsed.expiresAt, DateTime(2027, 12, 31));
      expect(parsed.detectedPromotion, isNull);
    });
  });

  group('Pepsi Graj o Szamę catalog & single-use voucher optimizer', () {
    test('contains all 23 eligible food products and resolves for vouchers',
        () {
      expect(PromoProductCatalog.pepsiGrajOSzameProducts.length, 23);

      final pizzaMatches = PromoProductCatalog.searchAll('80412801');
      expect(pizzaMatches.length, 1);
      expect(pizzaMatches.first.catalog, PromoCatalogId.pepsiGrajOSzame);
      expect(pizzaMatches.first.item.category, 'Pizza');

      final frytkiMatches = PromoProductCatalog.searchAll('FRYTKI 150G');
      expect(frytkiMatches.length, 2);
      expect(
        frytkiMatches.every((m) => m.catalog == PromoCatalogId.pepsiGrajOSzame),
        isTrue,
      );
    });

    test(
      'single-use vouchers are not stacked and forfeit unused change when target < nominal',
      () {
        final now = DateTime.now();
        final v1 = GiftCard(
          id: 1,
          cardKind: CardKind.voucher,
          cardNumber: '640IIC57',
          pin: '',
          productScope: 'Pepsi Graj o Szamę',
          balanceGrosze: 1000,
          createdAt: now,
          updatedAt: now,
        );
        final v2 = GiftCard(
          id: 2,
          cardKind: CardKind.voucher,
          cardNumber: '751JJD68',
          pin: '',
          productScope: 'Pepsi Graj o Szamę',
          balanceGrosze: 1000,
          createdAt: now,
          updatedAt: now,
        );

        // Target 14,99 zł with two 10 zł vouchers -> uses 1 voucher + 4,99 zł cash (never stacks 2 vouchers).
        final overRes = CardPaymentOptimizer.optimize(
          eligibleCards: [v1, v2],
          targetGrosze: 1499,
        );
        expect(overRes.plans, isNotEmpty);
        final overBest = overRes.plans.first;
        expect(overBest.steps.length, 1);
        expect(overBest.totalCoveredGrosze, 1000);
        expect(overBest.cashToPayGrosze, 499);
        expect(overBest.totalForfeitedGrosze, 0);

        // Target 7,50 zł with 10 zł voucher -> covers 7,50 zł, remaining 0, forfeited 2,50 zł!
        final underRes = CardPaymentOptimizer.optimize(
          eligibleCards: [v1],
          targetGrosze: 750,
        );
        final underBest = underRes.plans.first;
        expect(underBest.cashToPayGrosze, 0);
        expect(underBest.totalRemainingOnUsedCardsGrosze, 0);
        expect(underBest.totalForfeitedGrosze, 250);
        expect(underBest.steps.first.forfeitedGrosze, 250);
        expect(underBest.isExactMatch, isFalse);

        // Multi-transaction: a single 10 zł voucher used on a 6 zł purchase cannot be reused for a 2nd purchase.
        final multiRes = CardPaymentOptimizer.optimizeMultipleTransactions(
          eligibleCards: [v1],
          targetAmountsGrosze: [600, 400],
        );
        final multiBest = multiRes.plans.first;
        expect(multiBest.reusedCardsCount, 0);
        expect(multiBest.totalCoveredGrosze, 600);
        expect(multiBest.totalCashToPayGrosze, 400);
        expect(multiBest.totalForfeitedGrosze, 400);
      },
    );
  });

  group('Voucher controller, backup, and Pepsi Joy campaign', () {
    test(
      'preserves alphanumeric voucher codes, excludes from zabka refresh, supports custom promotions & JSON backup',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final settings = SettingsService(prefs);
        final repo1 = InMemoryWalletRepository();
        final backup1 = BackupService(db: repo1, settings: settings);
        final ctrl = WalletController(
          db: repo1,
          settings: settings,
          backupService: backup1,
        );
        await ctrl.initialize();

        await ctrl.addOrUpdateManualCard(
          cardNumber: '6012000000001234',
          pin: '1234',
          productScope: '7Days',
          balanceGrosze: 2000,
        );

        final batchRes = await ctrl.addVouchersBatch(
          codes: ['640iic57', '999zzk11'],
          promotionName: 'Pepsi Graj o Szamę',
          valueGrosze: 1000,
          expiresAt: DateTime(2027, 9, 30),
        );
        expect(batchRes.added, 2);

        // Add a custom future promotion voucher.
        await ctrl.addVouchersBatch(
          codes: ['LAYS2027A'],
          promotionName: 'Loteria Lay\'s',
          valueGrosze: 1500,
        );

        final pepsiVoucher = await repo1.getGiftCardByNumber('640IIC57');
        expect(pepsiVoucher, isNotNull);
        expect(pepsiVoucher!.isVoucher, isTrue);
        expect(pepsiVoucher.cardNumber, '640IIC57');
        expect(pepsiVoucher.pin, isEmpty);
        expect(pepsiVoucher.promoCatalog, PromoCatalogId.pepsiGrajOSzame);
        expect(pepsiVoucher.needsRefresh, isFalse);

        // Known voucher promotions include built-in + user's custom promotion.
        expect(
          ctrl.knownVoucherPromotions,
          containsAll(['Pepsi Graj o Szamę', 'Loteria Lay\'s']),
        );

        // Balance refresh queue must ONLY include gift cards, NEVER vouchers.
        final refreshQueue = ctrl.buildBalanceRefreshQueue();
        expect(refreshQueue.length, 1);
        expect(refreshQueue.first.isVoucher, isFalse);

        // Backup & restore into another repository preserves alphanumeric voucher codes & cardKind.
        final jsonText = await backup1.buildBackupJson();
        final repo2 = InMemoryWalletRepository();
        final backup2 = BackupService(db: repo2, settings: settings);
        final stats = await backup2.importFromJsonString(jsonText);
        expect(stats.cardsAdded, 4);

        final restored = await repo2.getGiftCardByNumber('640IIC57');
        expect(restored, isNotNull);
        expect(restored!.isVoucher, isTrue);
        expect(restored.balanceGrosze, 1000);
        expect(restored.productScope, 'Pepsi Graj o Szamę');

        // Pepsi pull-tab campaign: win saves voucher + marks code redeemed; noWin sets noWin status.
        final pullTabImport = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.pepsiGrajOSzame,
          rawText: 'TABWIN001\nTABLOSE02',
        );
        expect(pullTabImport.added, 2);

        final tab1 = await repo1.getPromoCodeByCode('TABWIN001');
        final tab2 = await repo1.getPromoCodeByCode('TABLOSE02');

        final wonVoucher = await ctrl.savePepsiRedeemedVoucher(
          promoCodeId: tab1!.id,
          promoCodeText: tab1.code,
          voucherCode: 'WIN88AB2',
          valueGrosze: 2000,
          expiresAtRaw: '30.09.2027',
        );
        expect(wonVoucher.cardNumber, 'WIN88AB2');
        expect(wonVoucher.balanceGrosze, 2000);
        expect(wonVoucher.isVoucher, isTrue);

        final tab1After = await repo1.getPromoCodeByCode('TABWIN001');
        expect(tab1After!.status, PromoCodeStatus.redeemed);

        await ctrl.recordPromoCodeNoWin(promoCodeId: tab2!.id!);
        final tab2After = await repo1.getPromoCodeByCode('TABLOSE02');
        expect(tab2After!.status, PromoCodeStatus.noWin);

        // Both won (redeemed) and noWin submitted today count toward the 10/day Pepsi limit.
        expect(ctrl.pepsiSubmissionsToday(), 2);
        expect(ctrl.pepsiRemainingToday(), 8);
        expect(ctrl.isPepsiDailyLimitReached(), isFalse);

        // Yesterday's date doesn't count today's entries.
        final tomorrow = DateTime.now().add(const Duration(days: 1));
        expect(ctrl.pepsiSubmissionsToday(now: tomorrow), 0);

        ctrl.dispose();
      },
    );

    test(
      'PepsiPromoApiClient parses open/closed/error states and Pepsi fill JS has no hooks or auto-submit',
      () async {
        final openClient = PepsiPromoApiClient(
          client: MockClient(
            (_) async => http.Response('{"participation_open":true}', 200),
          ),
        );
        final openStatus = await openClient.fetchParticipationStatus();
        expect(openStatus.isOpen, isTrue);
        expect(openStatus.hasError, isFalse);

        final closedClient = PepsiPromoApiClient(
          client: MockClient(
            (_) async => http.Response('{"participation_open":false}', 200),
          ),
        );
        final closedStatus = await closedClient.fetchParticipationStatus();
        expect(closedStatus.isOpen, isFalse);

        final errClient = PepsiPromoApiClient(
          client: MockClient((_) async => http.Response('error', 503)),
        );
        final errStatus = await errClient.fetchParticipationStatus();
        expect(errStatus.isOpen, isNull);
        expect(errStatus.hasError, isTrue);

        // Verify safe manual fill script does not monkey-patch fetch/XHR or auto-click submit.
        final fillJs = WebViewScripts.buildPepsiGrajOSzameFillJs(
          code: 'TEST1234',
        );
        expect(fillJs, isNot(contains('window.fetch')));
        expect(fillJs, isNot(contains('XMLHttpRequest')));
        expect(fillJs, isNot(contains('submitBtn.click')));
      },
    );
  });

  group('Voucher & Pepsi UI widget tests', () {
    testWidgets(
      'CardsScreen, CheckoutScreen, CardDetailScreen and PromoCodesScreen handle vouchers and Pepsi queue cleanly',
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
        final mockPepsiApi = PepsiPromoApiClient(
          client: MockClient(
            (_) async => http.Response('{"participation_open":true}', 200),
          ),
        );
        final controller = WalletController(
          db: db,
          settings: settings,
          backupService: backup,
          pepsiPromoApi: mockPepsiApi,
        );
        await controller.initialize();

        await controller.addVouchersBatch(
          codes: ['640IIC57'],
          promotionName: 'Pepsi Graj o Szamę',
          valueGrosze: 1000,
          expiresAt: DateTime(2027, 9, 30),
        );
        final voucher = controller.activeVouchers.first;

        // 1. CardsScreen displays voucher code, BON badge, and Bony filter chip.
        await tester.pumpWidget(ZabkaWalletApp(controller: controller));
        await tester.pumpAndSettle();

        expect(find.text('Bony (1)'), findsOneWidget);
        expect(find.text('Kod: 640IIC57'), findsOneWidget);
        expect(find.text('BON • Jednorazowy'), findsOneWidget);

        // 2. CheckoutScreen shows KOD BONU RABATOWEGO (not PIN) and marks used with Undo.
        await tester.pumpWidget(
          MaterialApp(
            home: CheckoutScreen(
              controller: controller,
              initialCards: [voucher],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('KOD BONU RABATOWEGO'), findsOneWidget);
        expect(find.text('PIN DO KASY'), findsNothing);
        expect(find.text('640IIC57'), findsAtLeastNWidgets(1));

        await tester.tap(find.text('Oznacz bon jako zużyty'));
        await tester.pumpAndSettle();

        final usedVoucher =
            controller.cards.firstWhere((c) => c.id == voucher.id);
        expect(usedVoucher.balanceGrosze, 0);
        expect(usedVoucher.needsRefresh, isFalse);

        await tester.tap(find.text('Cofnij'));
        await tester.pumpAndSettle();

        final restoredVoucher =
            controller.cards.firstWhere((c) => c.id == voucher.id);
        expect(restoredVoucher.balanceGrosze, 1000);

        // 3. CardDetailScreen shows 23 allowed products and voucher rules (no Odśwież saldo).
        await tester.pumpWidget(
          MaterialApp(
            home: CardDetailScreen(
              controller: controller,
              cardId: voucher.id!,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dozwolone produkty (23)'), findsOneWidget);
        expect(find.text('Regulamin'), findsOneWidget);
        expect(find.text('Odśwież saldo'), findsNothing);
        expect(find.text('Zasady realizacji bonu'), findsOneWidget);

        // 4. PromoCodesScreen shows Pepsi Graj o Szamę WebView queue card.
        await controller.addPromoCodesBulk(
          campaign: PromoCampaign.pepsiGrajOSzame,
          rawText: 'ZAWLECZKA1\nZAWLECZKA2',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: PromoCodesScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Pepsi Graj o Szamę'),
          findsAtLeastNWidgets(1),
        );
        expect(find.text('Odbierz bony Pepsi (2)'), findsOneWidget);
        expect(find.textContaining('Dzisiaj: 0 / 10'), findsOneWidget);
        expect(find.textContaining('30.12.2026'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Sprawdź'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Sprawdź'));
        await tester.pumpAndSettle();

        expect(find.text('Promocja aktywna'), findsOneWidget);

        // 5. Bulk promo code sheet counts and imports comma- and space-separated codes.
        await tester.tap(find.text('Wklej kody'));
        await tester.pumpAndSettle();

        expect(
          find.text('Oddziel nową linią, przecinkiem lub spacją'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byType(TextField).first,
          'AAA1111111, BBB2222222 CCC3333333\nDDD4444444',
        );
        await tester.pumpAndSettle();

        expect(find.text('Dodaj do kolejki (4)'), findsOneWidget);
        await tester.tap(find.text('Dodaj do kolejki (4)'));
        await tester.pumpAndSettle();

        expect(
          controller.promoCodes.map((p) => p.code),
          containsAll(['AAA1111111', 'BBB2222222', 'CCC3333333', 'DDD4444444']),
        );

        controller.dispose();
      },
    );
  });
}
