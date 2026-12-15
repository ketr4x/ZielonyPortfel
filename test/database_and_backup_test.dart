import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zabka_wallet/models/gift_card.dart';
import 'package:zabka_wallet/models/promo_code.dart';
import 'package:zabka_wallet/services/backup_service.dart';
import 'package:zabka_wallet/services/gamingcards_api.dart';
import 'package:zabka_wallet/services/settings_service.dart';
import 'package:zabka_wallet/state/wallet_controller.dart';

import 'in_memory_wallet_repository.dart';

void main() {
  group('BackupService & WalletController', () {
    test('exports JSON backup and merges non-destructively into another store',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = SettingsService(prefs);

      final db1 = InMemoryWalletRepository();
      final db2 = InMemoryWalletRepository();

      await db1.upsertGroup('Weekend', 0xFF006837);
      await db1.insertPromoCodesBatch(
        campaign: PromoCampaign.gamingZabka,
        codes: ['GAMING0001'],
        accessPin: '112233',
      );
      final now = DateTime.now();
      await db1.upsertGiftCard(
        GiftCard(
          cardNumber: '6012000000000001',
          pin: '9988',
          balanceGrosze: 1500,
          customGroup: 'Weekend',
          lastCheckedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      // Existing unrelated card in target store must stay untouched.
      await db2.upsertGiftCard(
        GiftCard(
          cardNumber: '6012000000009999',
          pin: '1111',
          balanceGrosze: 500,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final backup1 = BackupService(db: db1, settings: settings);
      final backup2 = BackupService(db: db2, settings: settings);

      final exportedJson = await backup1.buildBackupJson();
      final stats = await backup2.importFromJsonString(exportedJson);

      expect(stats.groupsAdded, 1);
      expect(stats.promoCodesAdded, 1);
      expect(stats.cardsAdded, 1);

      final allCards = await db2.getAllGiftCards();
      expect(allCards.length, 2);
      final imported = await db2.getGiftCardByNumber('6012000000000001');
      expect(imported!.balanceGrosze, 1500);
      expect(imported.customGroup, 'Weekend');
    });

    test(
      'WalletController runs Gamingcards queue, saves card, and flags checkout use',
      () async {
        SharedPreferences.setMockInitialValues({
          'default_access_pin': '123456',
          'gaming_request_delay_ms': 1000,
        });
        final prefs = await SharedPreferences.getInstance();
        final settings = SettingsService(prefs);
        final repo = InMemoryWalletRepository();
        final backup = BackupService(db: repo, settings: settings);

        var step = 0;
        final mockHttp = MockClient((_) async {
          step++;
          if (step == 1) {
            return http.Response(
              jsonEncode({
                'success': false,
                'data': {'code': 'setup_required'},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'card_number': '6012999988887777',
                'pin': '4567',
                'expires_at': '2026-12-31',
              },
            }),
            200,
          );
        });

        final ctrl = WalletController(
          db: repo,
          settings: settings,
          backupService: backup,
          gamingcardsApi: GamingcardsApiClient(client: mockHttp),
        );
        await ctrl.initialize();

        final importRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'CODE123456\nCODE123456',
        );
        expect(importRes.added, 1);

        // Mistakenly added code under wrong campaign gets reassigned when re-pasted or moved.
        final wrongRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'WRONG7DAYS',
        );
        expect(wrongRes.added, 1);
        final movedRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.sevenDaysGameticon,
          rawText: 'WRONG7DAYS',
        );
        expect(movedRes.reassigned, 1);
        final movedPromo = await repo.getPromoCodeByCode('WRONG7DAYS');
        expect(movedPromo!.campaign, PromoCampaign.sevenDaysGameticon);
        expect(movedPromo.status, PromoCodeStatus.pending);

        await ctrl.runGamingcardsQueue();
        expect(ctrl.gamingQueue.succeeded, 1);
        expect(ctrl.cards.length, 1);
        expect(ctrl.cards.first.cardNumber, '6012999988887777');
        expect(ctrl.cards.first.pin, '4567');

        await ctrl.markCardUsedAtCheckout(ctrl.cards.first.id!);
        expect(ctrl.cardsNeedingRefresh.length, 1);
        expect(ctrl.buildBalanceRefreshQueue(onlyFlaggedOrUnknown: true).length, 1);

        // Exhaustion test: code that fails on BOTH Gamingcards and 7Days is excluded from all queues & moves.
        await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'DEADCODE99',
        );
        final dead = await repo.getPromoCodeByCode('DEADCODE99');
        final ex1 = await ctrl.recordPromoCodeFailure(
          promoCodeId: dead!.id!,
          campaign: PromoCampaign.gamingZabka,
          status: PromoCodeStatus.invalid,
          message: 'Nieprawidłowy',
          markCampaignFailed: true,
        );
        expect(ex1, isFalse);
        expect(
          ctrl
              .movableInvalidCodes(
                fromCampaign: PromoCampaign.gamingZabka,
                toCampaign: PromoCampaign.sevenDaysGameticon,
              )
              .any((p) => p.code == 'DEADCODE99'),
          isTrue,
        );

        await ctrl.moveInvalidCodesToCampaign(
          fromCampaign: PromoCampaign.gamingZabka,
          toCampaign: PromoCampaign.sevenDaysGameticon,
        );
        final ex2 = await ctrl.recordPromoCodeFailure(
          promoCodeId: dead.id!,
          campaign: PromoCampaign.sevenDaysGameticon,
          status: PromoCodeStatus.invalid,
          message: 'Nie znaleziono',
          markCampaignFailed: true,
        );
        expect(ex2, isTrue);
        expect(ctrl.exhaustedPromoCodes.any((p) => p.code == 'DEADCODE99'), isTrue);
        expect(
          ctrl.pendingCodesFor(PromoCampaign.gamingZabka).any((p) => p.code == 'DEADCODE99'),
          isFalse,
        );
        expect(
          ctrl.pendingCodesFor(PromoCampaign.sevenDaysGameticon).any((p) => p.code == 'DEADCODE99'),
          isFalse,
        );
        expect(
          ctrl
              .movableInvalidCodes(
                fromCampaign: PromoCampaign.sevenDaysGameticon,
                toCampaign: PromoCampaign.gamingZabka,
              )
              .any((p) => p.code == 'DEADCODE99'),
          isFalse,
        );

        // Re-pasting an exhausted code must NOT resurrect it into any queue.
        final rePaste = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'DEADCODE99',
        );
        expect(rePaste.added, 0);
        expect(rePaste.reassigned, 0);

        final purged = await ctrl.deleteAllExhaustedPromoCodes();
        expect(purged, 1);

        ctrl.dispose();
      },
    );

    test(
      'WalletController supports estimated checkout balance, undo, sort modes, auto-archive and batch actions',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final settings = SettingsService(prefs);
        final repo = InMemoryWalletRepository();
        final backup = BackupService(db: repo, settings: settings);
        final ctrl = WalletController(
          db: repo,
          settings: settings,
          backupService: backup,
        );
        await ctrl.initialize();

        final soon = DateTime.now().add(const Duration(days: 5));
        final later = DateTime.now().add(const Duration(days: 90));

        final c1 = await ctrl.addOrUpdateManualCard(
          cardNumber: '6012000000000001',
          pin: '1111',
          productScope: '7Days',
          balanceGrosze: 3000,
          expiresAt: later,
        );
        final c2 = await ctrl.addOrUpdateManualCard(
          cardNumber: '6012000000000002',
          pin: '2222',
          productScope: '7Days',
          balanceGrosze: 500,
          expiresAt: soon,
        );
        final c3 = await ctrl.addOrUpdateManualCard(
          cardNumber: '6012000000000003',
          pin: '3333',
          productScope: '7Days',
          balanceGrosze: 0,
        );

        // Expiring soon metrics
        expect(ctrl.expiringSoonActiveCards.map((c) => c.id), [c2.id]);
        expect(ctrl.expiringSoonBalanceGrosze, 500);

        // Sort modes: balanceAsc puts 5,00 zł before 30,00 zł, balanceDesc reverses
        await ctrl.setSortMode(CardSortMode.balanceAsc);
        expect(ctrl.filteredCards.map((c) => c.id).toList(), [c2.id, c1.id]);

        await ctrl.setSortMode(CardSortMode.balanceDesc);
        expect(ctrl.filteredCards.map((c) => c.id).toList(), [c1.id, c2.id]);

        // Sort mode persists across restarts
        final ctrlReloaded = WalletController(
          db: repo,
          settings: settings,
          backupService: backup,
        );
        expect(ctrlReloaded.sortMode, CardSortMode.balanceDesc);
        ctrlReloaded.dispose();

        // Estimated checkout deduction updates balance & marks estimated + needsRefresh
        await ctrl.markCardUsedAtCheckout(
          c1.id!,
          estimatedRemainingGrosze: 1000,
        );
        final updatedC1 = ctrl.cards.firstWhere((c) => c.id == c1.id);
        expect(updatedC1.balanceGrosze, 1000);
        expect(updatedC1.balanceIsEstimated, isTrue);
        expect(updatedC1.needsRefresh, isTrue);
        expect(updatedC1.formattedBalance, '~10,00 zł');

        // Undo restores exact prior state
        await ctrl.restoreCardCheckoutState(
          cardId: c1.id!,
          previousBalanceGrosze: 3000,
          previousBalanceIsEstimated: false,
          previousNeedsRefresh: false,
          previousMarkedUsedAt: null,
        );
        final restoredC1 = ctrl.cards.firstWhere((c) => c.id == c1.id);
        expect(restoredC1.balanceGrosze, 3000);
        expect(restoredC1.balanceIsEstimated, isFalse);
        expect(restoredC1.needsRefresh, isFalse);

        // Archive all verified depleted (c3 is verified 0,00 zł; estimated 0,00 zł stays for refresh)
        await ctrl.markCardUsedAtCheckout(
          c2.id!,
          estimatedRemainingGrosze: 0,
        );
        expect(ctrl.unarchivedDepletedCards.length, 2);
        expect(ctrl.verifiedDepletedCards.length, 1);

        final archivedDepleted = await ctrl.archiveAllDepletedCards();
        expect(archivedDepleted, 1);
        expect(
          ctrl.cards.firstWhere((c) => c.id == c3.id).isArchived,
          isTrue,
        );
        expect(
          ctrl.cards.firstWhere((c) => c.id == c2.id).isArchived,
          isFalse,
        );

        // Auto-archive on confirmed 0,00 zł balance from zabka.pl
        await ctrl.setAutoArchiveDepleted(true);
        await ctrl.applyZabkaBalancePayload(
          cardNumber: '6012000000000002',
          payload: const {
            'profileId': 'f397e048-d06b-4d16-a9d7-7069e89fa009',
            'details': '''
              <ul class="voucher-details__list">
                <li class="voucher-details__item">
                  <span class="voucher-details__left-text">Aktualne saldo</span>
                  <span class="voucher-details__right-text">0,00 zł</span>
                </li>
              </ul>
            ''',
          },
        );
        final confirmedC2 = ctrl.cards.firstWhere((c) => c.id == c2.id);
        expect(confirmedC2.balanceIsEstimated, isFalse);
        expect(confirmedC2.needsRefresh, isFalse);
        expect(confirmedC2.isArchived, isTrue);

        // Batch group assignment & batch archive
        await ctrl.addOrUpdateGroup('Na weekend', 0xFF006837);
        final groupedCount =
            await ctrl.setCardsGroupBatch([c1.id!, c2.id!], 'Na weekend');
        expect(groupedCount, 2);
        expect(
          ctrl.cards.firstWhere((c) => c.id == c1.id).customGroup,
          'Na weekend',
        );

        ctrl.dispose();
      },
    );

    test(
      'addPromoCodesBulk parses codes separated by commas, spaces, tabs, semicolons and newlines',
      () async {
        expect(
          WalletController.parsePromoCodes(
            'CODE000001, CODE000002  CODE000003\nCODE000004;CODE000005\tCODE000001 , ',
          ),
          [
            'CODE000001',
            'CODE000002',
            'CODE000003',
            'CODE000004',
            'CODE000005',
          ],
        );

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final settings = SettingsService(prefs);
        final repo = InMemoryWalletRepository();
        final backup = BackupService(db: repo, settings: settings);
        final ctrl = WalletController(
          db: repo,
          settings: settings,
          backupService: backup,
        );
        await ctrl.initialize();

        final spaceRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'SPACE00001 SPACE00002   SPACE00003',
        );
        expect(spaceRes.added, 3);

        final commaRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.gamingZabka,
          rawText: 'COMMA00001,COMMA00002, COMMA00003',
        );
        expect(commaRes.added, 3);

        final mixedRes = await ctrl.addPromoCodesBulk(
          campaign: PromoCampaign.pepsiGrajOSzame,
          rawText: 'MIX1, MIX2 MIX3\nMIX4;MIX2',
        );
        expect(mixedRes.added, 4);

        final allCodes = ctrl.promoCodes.map((p) => p.code).toSet();
        expect(
          allCodes,
          containsAll([
            'SPACE00001',
            'SPACE00002',
            'SPACE00003',
            'COMMA00001',
            'COMMA00002',
            'COMMA00003',
            'MIX1',
            'MIX2',
            'MIX3',
            'MIX4',
          ]),
        );

        ctrl.dispose();
      },
    );
  });
}
