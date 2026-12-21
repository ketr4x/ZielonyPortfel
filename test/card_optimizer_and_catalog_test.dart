import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zabka_wallet/data/promo_product_catalog.dart';
import 'package:zabka_wallet/models/card_profile.dart';
import 'package:zabka_wallet/models/gift_card.dart';
import 'package:zabka_wallet/services/card_optimizer.dart';

void main() {
  GiftCard makeCard({
    required int id,
    required int balanceGrosze,
    String? productScope,
    String? profileId,
    DateTime? expiresAt,
  }) {
    final now = DateTime.now();
    return GiftCard(
      id: id,
      cardNumber: '601200000000${id.toString().padLeft(4, '0')}',
      pin: '1234',
      balanceGrosze: balanceGrosze,
      productScope: productScope,
      profileId: profileId,
      expiresAt: expiresAt,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('CardPaymentOptimizer (max 2 cards / tx)', () {
    test('prefers exact 2-card combo draining BOTH cards to 0,00 zł over 1 larger card', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 3000, productScope: 'Gamingcards'),
        makeCard(id: 2, balanceGrosze: 1000, productScope: 'Gamingcards'),
        makeCard(id: 3, balanceGrosze: 1500, productScope: 'Gamingcards'),
      ];

      final res = CardPaymentOptimizer.optimize(
        eligibleCards: cards,
        targetGrosze: 2500,
      );

      expect(res.plans, isNotEmpty);
      final best = res.plans.first;
      expect(best.steps.length, 2);
      expect(best.zeroedCardsCount, 2);
      expect(best.cashToPayGrosze, 0);
      expect(best.totalRemainingOnUsedCardsGrosze, 0);
      // Smaller card first
      expect(best.steps[0].card.id, 2);
      expect(best.steps[1].card.id, 3);
    });

    test('prefers 2-card combo draining 1 card to 0,00 zł over 1 card leaving leftover', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 3000, productScope: 'Gamingcards'),
        makeCard(id: 2, balanceGrosze: 1200, productScope: 'Gamingcards'),
        makeCard(id: 3, balanceGrosze: 2000, productScope: 'Gamingcards'),
      ];

      // Buying 25,00 zł:
      // Option A: 12,00 (→ 0,00) + 20,00 (→ 7,00) = 1 card zeroed!
      // Option B: 30,00 (→ 5,00) = 0 cards zeroed.
      final res = CardPaymentOptimizer.optimize(
        eligibleCards: cards,
        targetGrosze: 2500,
      );

      final best = res.plans.first;
      expect(best.steps.length, 2);
      expect(best.zeroedCardsCount, 1);
      expect(best.steps[0].card.id, 2);
      expect(best.steps[0].remainingAfterGrosze, 0);
      expect(best.steps[1].card.id, 3);
      expect(best.steps[1].amountUsedGrosze, 1300);
      expect(best.steps[1].remainingAfterGrosze, 700);
    });

    test('enforces max 2 cards even when 3 cards would be needed, showing cash top-up', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 2000, productScope: '7Days'),
        makeCard(id: 2, balanceGrosze: 2000, productScope: '7Days'),
        makeCard(id: 3, balanceGrosze: 2000, productScope: '7Days'),
      ];

      // Target: 50,00 zł (e.g. Allegro 50 PLN) with three 20 zł cards -> max 2 cards = 40 zł + 10 zł cash
      final res = CardPaymentOptimizer.optimize(
        eligibleCards: cards,
        targetGrosze: 5000,
      );

      final best = res.plans.first;
      expect(best.steps.length, 2);
      expect(best.totalCoveredGrosze, 4000);
      expect(best.cashToPayGrosze, 1000);
      expect(best.zeroedCardsCount, 2);
    });

    test('never suggests redundant 2-card pair when card 1 alone covers target', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 3000, productScope: 'Gamingcards'),
        makeCard(id: 2, balanceGrosze: 3000, productScope: 'Gamingcards'),
      ];

      final res = CardPaymentOptimizer.optimize(
        eligibleCards: cards,
        targetGrosze: 1000,
      );

      expect(res.plans.every((p) => p.steps.length == 1), isTrue);
    });
  });

  group('CardPaymentOptimizer.optimizeMultipleTransactions', () {
    test('reuses leftover card balance across 2 consecutive transactions to zero all 3 cards', () {
      // Three 20 zł cards for two 30 zł purchases:
      // Tx1: 20 (→ 0) + 20 (→ 10)
      // Tx2: 10 (reused → 0) + 20 (→ 0)
      final cards = [
        makeCard(id: 1, balanceGrosze: 2000, productScope: '7Days'),
        makeCard(id: 2, balanceGrosze: 2000, productScope: '7Days'),
        makeCard(id: 3, balanceGrosze: 2000, productScope: '7Days'),
      ];

      final res = CardPaymentOptimizer.optimizeMultipleTransactions(
        eligibleCards: cards,
        targetAmountsGrosze: [3000, 3000],
      );

      expect(res.plans, isNotEmpty);
      final best = res.plans.first;
      expect(best.transactions.length, 2);
      expect(best.totalCashToPayGrosze, 0);
      expect(best.isExactMatch, isTrue);
      expect(best.zeroedCardsCount, 3);
      expect(best.uniqueCardsUsedCount, 3);
      expect(best.reusedCardsCount, 1);

      // Flattened steps should carry transaction metadata and flag the reused card.
      final flat = best.flattenedSteps;
      expect(flat.length, 4);
      expect(flat[0].transactionIndex, 1);
      expect(flat[1].transactionIndex, 1);
      expect(flat[2].transactionIndex, 2);
      expect(flat[2].isReusedFromPreviousTx, isTrue);
      expect(flat[2].startingBalanceGrosze, 1000);
      expect(flat[2].remainingAfterGrosze, 0);
      expect(flat[3].transactionIndex, 2);
    });

    test('finds non-greedy 1-card tx1 + 2-card tx2 reuse plan with 0 leftover', () {
      // Cards: [35, 15, 30], Targets: [25, 25]
      // Optimal: Tx1 = 35 (→ 10), Tx2 = 10 (reused → 0) + 15 (→ 0) => 2 zeroed, 0 leftover!
      // Greedy Tx1 = 15 + 30 (→ 20), Tx2 = 20 + 35 (→ 30) => 2 zeroed, 30 leftover!
      final cards = [
        makeCard(id: 1, balanceGrosze: 3500, productScope: 'Gamingcards'),
        makeCard(id: 2, balanceGrosze: 1500, productScope: 'Gamingcards'),
        makeCard(id: 3, balanceGrosze: 3000, productScope: 'Gamingcards'),
      ];

      final res = CardPaymentOptimizer.optimizeMultipleTransactions(
        eligibleCards: cards,
        targetAmountsGrosze: [2500, 2500],
      );

      expect(res.plans, isNotEmpty);
      final best = res.plans.first;
      expect(best.totalCashToPayGrosze, 0);
      expect(best.zeroedCardsCount, 2);
      expect(best.totalRemainingOnUsedCardsGrosze, 0);
      expect(best.isExactMatch, isTrue);
      expect(best.reusedCardsCount, 1);
      expect(best.transactions[0].steps.length, 1);
      expect(best.transactions[0].steps.first.card.id, 1);
      expect(best.transactions[1].steps.length, 2);
    });

    test('handles 3 consecutive transactions optimally with card reuse', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 2500, productScope: '7Days'),
        makeCard(id: 2, balanceGrosze: 2500, productScope: '7Days'),
        makeCard(id: 3, balanceGrosze: 2500, productScope: '7Days'),
      ];

      final res = CardPaymentOptimizer.optimizeMultipleTransactions(
        eligibleCards: cards,
        targetAmountsGrosze: [2000, 2000, 3500],
      );

      expect(res.plans, isNotEmpty);
      final best = res.plans.first;
      expect(best.transactions.length, 3);
      expect(best.totalCashToPayGrosze, 0);
      expect(best.isExactMatch, isTrue);
      expect(best.zeroedCardsCount, 3);
    });

    test('handles partial wallet coverage across 2 transactions gracefully', () {
      final cards = [
        makeCard(id: 1, balanceGrosze: 3000, productScope: '7Days'),
      ];

      final res = CardPaymentOptimizer.optimizeMultipleTransactions(
        eligibleCards: cards,
        targetAmountsGrosze: [4000, 2000],
      );

      expect(res.plans, isNotEmpty);
      final best = res.plans.first;
      expect(best.totalCoveredGrosze, 3000);
      expect(best.totalCashToPayGrosze, 3000);
      expect(best.zeroedCardsCount, 1);
    });

    test('stays fast with 35 distinct-balance cards across 3 transactions', () {
      final cards = [
        for (var i = 1; i <= 35; i++)
          makeCard(
            id: i,
            balanceGrosze: 500 + i * 137,
            productScope: i.isEven ? '7Days' : 'Gamingcards',
          ),
      ];

      final sw = Stopwatch()..start();
      final res = CardPaymentOptimizer.optimizeMultipleTransactions(
        eligibleCards: cards,
        targetAmountsGrosze: [2500, 3500, 2000],
      );
      sw.stop();

      expect(res.plans, isNotEmpty);
      expect(res.plans.first.totalCashToPayGrosze, 0);
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });

  group('PromoProductCatalog', () {
    test('contains exact products from all promo PDFs and distinguishes Steam vs Allegro vs Mikołaj', () {
      expect(PromoProductCatalog.milkaNussbeisserProducts.length, 157);
      expect(PromoProductCatalog.mondelezMikolajProducts.length, 153);
      expect(PromoProductCatalog.sevenDaysProducts.length, greaterThan(70));

      // Steam Wallet is allowed ONLY on Milka / Gaming (30 zł), NOT on Mikołaj / Mondelez (20 zł).
      final steamMatches = PromoProductCatalog.searchAll('Steam Wallet 40');
      expect(steamMatches.length, 1);
      expect(
        steamMatches.first.catalog,
        PromoCatalogId.milkaNussbeisserGaming,
      );
      expect(
        PromoProductCatalog.mondelezMikolajProducts
            .any((p) => p.name.toLowerCase().contains('steam')),
        isFalse,
      );

      final allegroMatches = PromoProductCatalog.searchAll('Allegro 50 PLN');
      expect(allegroMatches.length, 1);
      expect(allegroMatches.first.catalog, PromoCatalogId.sevenDaysGaming);

      // PlayStation Store 50 PLN is allowed in Milka Gaming, 7Days Gaming, and Mikołaj / Mondelez.
      final psMatches = PromoProductCatalog.searchAll('PlayStation Store 50 PLN');
      expect(psMatches.length, 3);
      expect(
        psMatches.map((m) => m.catalog).toSet(),
        {
          PromoCatalogId.milkaNussbeisserGaming,
          PromoCatalogId.sevenDaysGaming,
          PromoCatalogId.mondelezMikolaj,
        },
      );

      // Mondelez sweets appear in both Milka Gaming and Mikołaj / Mondelez.
      final milkaMatches =
          PromoProductCatalog.searchAll('CZEKOLADA MILKA ALPINE MILK 90G');
      expect(
        milkaMatches.map((m) => m.catalog).toSet(),
        {
          PromoCatalogId.milkaNussbeisserGaming,
          PromoCatalogId.mondelezMikolaj,
        },
      );
    });

    test('resolves Mikołaj / Mondelez cards reliably even if zabka.pl assigns Milka profileId', () {
      final mikolajCard = makeCard(
        id: 10,
        balanceGrosze: 2000,
        productScope: 'Mikołaj / Mondelez',
        profileId: PromoProductCatalog.milkaProfileUuid,
        expiresAt: DateTime(2027, 1, 30),
      );
      final milkaGamingCard = makeCard(
        id: 11,
        balanceGrosze: 3000,
        productScope: 'Gamingcards',
        profileId: PromoProductCatalog.milkaProfileUuid,
      );

      expect(mikolajCard.promoCatalog, PromoCatalogId.mondelezMikolaj);
      expect(mikolajCard.displayType, 'Mikołaj / Mondelez (20 zł)');
      expect(
        ZabkaCardProfiles.colorFor(
          mikolajCard.profileId,
          mikolajCard.productScope,
        ),
        const Color(0xFFB71C1C),
      );
      expect(
        ZabkaCardProfiles.iconFor(
          mikolajCard.profileId,
          mikolajCard.productScope,
        ),
        Icons.redeem,
      );

      // Optimizer excludes Mikołaj card when buying Steam (only milkaNussbeisserGaming),
      // and includes it when buying PlayStation Store / Mondelez sweets.
      final steamEligible = CardPaymentOptimizer.filterEligibleCards(
        allCards: [mikolajCard, milkaGamingCard],
        allowedCatalogs: {PromoCatalogId.milkaNussbeisserGaming},
      );
      expect(steamEligible.map((c) => c.id), [11]);

      final psEligible = CardPaymentOptimizer.filterEligibleCards(
        allCards: [mikolajCard, milkaGamingCard],
        allowedCatalogs: {
          PromoCatalogId.milkaNussbeisserGaming,
          PromoCatalogId.mondelezMikolaj,
        },
      );
      expect(psEligible.map((c) => c.id), [10, 11]);
    });
  });
}
