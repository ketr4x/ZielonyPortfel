import 'package:flutter_test/flutter_test.dart';
import 'package:zabka_wallet/data/promo_product_catalog.dart';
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

  group('PromoProductCatalog', () {
    test('contains exact products from both PDFs and distinguishes Steam vs Allegro', () {
      expect(PromoProductCatalog.milkaNussbeisserProducts.length, greaterThan(140));
      expect(PromoProductCatalog.sevenDaysProducts.length, greaterThan(70));

      final steamMatches = PromoProductCatalog.searchAll('Steam Wallet 40');
      expect(steamMatches.length, 1);
      expect(
        steamMatches.first.catalog,
        PromoCatalogId.milkaNussbeisserGaming,
      );

      final allegroMatches = PromoProductCatalog.searchAll('Allegro 50 PLN');
      expect(allegroMatches.length, 1);
      expect(allegroMatches.first.catalog, PromoCatalogId.sevenDaysGaming);

      final psMatches = PromoProductCatalog.searchAll('PlayStation Store 50 PLN');
      expect(psMatches.length, 2);
    });
  });
}
