import '../data/promo_product_catalog.dart';
import '../models/gift_card.dart';

class CardSpendStep {
  const CardSpendStep({
    required this.card,
    required this.amountUsedGrosze,
    required this.remainingAfterGrosze,
  });

  final GiftCard card;
  final int amountUsedGrosze;
  final int remainingAfterGrosze;

  bool get willZeroOut => remainingAfterGrosze == 0;
}

class CardPaymentPlan {
  const CardPaymentPlan({
    required this.steps,
    required this.targetGrosze,
    required this.totalCoveredGrosze,
    required this.cashToPayGrosze,
    required this.zeroedCardsCount,
    required this.totalRemainingOnUsedCardsGrosze,
    required this.earliestExpiryEpochMs,
    required this.summaryReason,
  });

  /// Ordered steps: scan step[0] first (so it drains to 0,00 zł), then step[1].
  final List<CardSpendStep> steps;
  final int targetGrosze;
  final int totalCoveredGrosze;
  final int cashToPayGrosze;
  final int zeroedCardsCount;
  final int totalRemainingOnUsedCardsGrosze;
  final int earliestExpiryEpochMs;
  final String summaryReason;

  bool get coversFully => cashToPayGrosze == 0;
  bool get isExactMatch =>
      cashToPayGrosze == 0 && totalRemainingOnUsedCardsGrosze == 0;

  List<GiftCard> get orderedCards => steps.map((s) => s.card).toList();
}

class CardOptimizationResult {
  const CardOptimizationResult({
    required this.plans,
    required this.eligibleCount,
    required this.unknownBalanceCount,
    required this.totalAvailableGrosze,
  });

  final List<CardPaymentPlan> plans;
  final int eligibleCount;
  final int unknownBalanceCount;
  final int totalAvailableGrosze;
}

class CardPaymentOptimizer {
  CardPaymentOptimizer._();

  static const int maxCardsPerTransaction = 2;
  static const String universalProfileUuid =
      'f397e048-d06b-4d16-a9d7-7069e89fa009';

  static bool isUniversalCard(GiftCard card) {
    if (card.promoCatalog != null) return false;
    final profile = (card.profileId ?? '').toLowerCase();
    final scope = (card.productScope ?? '').toLowerCase();
    return profile == universalProfileUuid || scope.contains('uniwersal');
  }

  /// Filters cards eligible for a given category label, custom group, or set of promo catalogs.
  static List<GiftCard> filterEligibleCards({
    required List<GiftCard> allCards,
    Set<PromoCatalogId>? allowedCatalogs,
    String? displayTypeFilter,
    String? customGroupFilter,
    bool includeUniversal = false,
  }) {
    return allCards.where((card) {
      if (card.isArchived || card.isExpired) return false;
      if (card.balanceGrosze != null && card.balanceGrosze! <= 0) return false;

      if (allowedCatalogs != null && allowedCatalogs.isNotEmpty) {
        final cardCatalog = card.promoCatalog;
        if (cardCatalog != null && allowedCatalogs.contains(cardCatalog)) {
          return true;
        }
        return includeUniversal && isUniversalCard(card);
      }

      if (customGroupFilter != null && customGroupFilter.isNotEmpty) {
        if (card.customGroup == customGroupFilter) return true;
        return includeUniversal && isUniversalCard(card);
      }

      if (displayTypeFilter != null && displayTypeFilter.isNotEmpty) {
        if (card.displayType == displayTypeFilter) return true;
        return includeUniversal && isUniversalCard(card);
      }

      return true;
    }).toList();
  }

  /// Finds the best 1-card and 2-card combinations (Żabka limit: max 2 cards/tx)
  /// to cover [targetGrosze] while maximizing cards drained to 0,00 zł.
  static CardOptimizationResult optimize({
    required List<GiftCard> eligibleCards,
    required int targetGrosze,
    int maxResults = 5,
  }) {
    if (targetGrosze <= 0) {
      return CardOptimizationResult(
        plans: const [],
        eligibleCount: eligibleCards.length,
        unknownBalanceCount:
            eligibleCards.where((c) => c.balanceGrosze == null).length,
        totalAvailableGrosze: eligibleCards.fold<int>(
          0,
          (acc, c) => acc + (c.balanceGrosze ?? 0),
        ),
      );
    }

    final unknownCount =
        eligibleCards.where((c) => c.balanceGrosze == null).length;
    final pricedCards = eligibleCards
        .where((c) => c.balanceGrosze != null && c.balanceGrosze! > 0)
        .toList();
    final totalAvailable =
        pricedCards.fold<int>(0, (acc, c) => acc + c.balanceGrosze!);

    final candidates = <CardPaymentPlan>[];

    // 1-card plans
    for (final card in pricedCards) {
      final bal = card.balanceGrosze!;
      final used = bal >= targetGrosze ? targetGrosze : bal;
      final rem = bal - used;
      final cash = targetGrosze - used;
      final zeroed = rem == 0 ? 1 : 0;

      candidates.add(
        CardPaymentPlan(
          steps: [
            CardSpendStep(
              card: card,
              amountUsedGrosze: used,
              remainingAfterGrosze: rem,
            ),
          ],
          targetGrosze: targetGrosze,
          totalCoveredGrosze: used,
          cashToPayGrosze: cash,
          zeroedCardsCount: zeroed,
          totalRemainingOnUsedCardsGrosze: rem,
          earliestExpiryEpochMs: _expirySortKey(card),
          summaryReason: _buildReason(
            cashToPay: cash,
            zeroed: zeroed,
            cardCount: 1,
            remaining: rem,
          ),
        ),
      );
    }

    // 2-card plans (max 2 gift cards per transaction)
    for (var i = 0; i < pricedCards.length; i++) {
      for (var j = i + 1; j < pricedCards.length; j++) {
        final a = pricedCards[i];
        final b = pricedCards[j];

        // Put smaller-balance card first so it gets completely drained to 0,00 zł.
        // If equal, put earlier-expiring card first.
        final first = _shouldBeFirst(a, b) ? a : b;
        final second = identical(first, a) ? b : a;

        final bal1 = first.balanceGrosze!;
        final bal2 = second.balanceGrosze!;

        // Skip redundant pairs where the first card alone already covers the entire target.
        if (bal1 >= targetGrosze) continue;

        final used1 = bal1; // Always drains card 1 to 0,00 zł!
        final remainingTarget = targetGrosze - used1;
        final used2 = bal2 >= remainingTarget ? remainingTarget : bal2;
        final rem2 = bal2 - used2;
        final totalCovered = used1 + used2;
        final cash = targetGrosze - totalCovered;
        final zeroed = 1 + (rem2 == 0 ? 1 : 0);

        final expiryKey = _minInt(_expirySortKey(first), _expirySortKey(second));

        candidates.add(
          CardPaymentPlan(
            steps: [
              CardSpendStep(
                card: first,
                amountUsedGrosze: used1,
                remainingAfterGrosze: 0,
              ),
              CardSpendStep(
                card: second,
                amountUsedGrosze: used2,
                remainingAfterGrosze: rem2,
              ),
            ],
            targetGrosze: targetGrosze,
            totalCoveredGrosze: totalCovered,
            cashToPayGrosze: cash,
            zeroedCardsCount: zeroed,
            totalRemainingOnUsedCardsGrosze: rem2,
            earliestExpiryEpochMs: expiryKey,
            summaryReason: _buildReason(
              cashToPay: cash,
              zeroed: zeroed,
              cardCount: 2,
              remaining: rem2,
            ),
          ),
        );
      }
    }

    candidates.sort(_comparePlans);

    // Deduplicate plans that have the exact same card balance profile & outcome so top 5 are diverse.
    final deduped = <CardPaymentPlan>[];
    final seenSignatures = <String>{};
    for (final plan in candidates) {
      final sig = plan.steps
          .map((s) => '${s.card.displayType}:${s.card.balanceGrosze}')
          .join('+');
      if (deduped.isEmpty || seenSignatures.add(sig)) {
        deduped.add(plan);
        seenSignatures.add(sig);
      }
      if (deduped.length >= maxResults) break;
    }

    return CardOptimizationResult(
      plans: deduped,
      eligibleCount: eligibleCards.length,
      unknownBalanceCount: unknownCount,
      totalAvailableGrosze: totalAvailable,
    );
  }

  static bool _shouldBeFirst(GiftCard a, GiftCard b) {
    final balA = a.balanceGrosze ?? 0;
    final balB = b.balanceGrosze ?? 0;
    if (balA != balB) return balA < balB;
    return _expirySortKey(a) <= _expirySortKey(b);
  }

  static int _comparePlans(CardPaymentPlan a, CardPaymentPlan b) {
    // 1. Full coverage beats partial coverage.
    if (a.coversFully != b.coversFully) {
      return a.coversFully ? -1 : 1;
    }

    if (a.coversFully && b.coversFully) {
      // 2. Maximize number of cards drained to 0,00 zł (2 > 1 > 0).
      if (a.zeroedCardsCount != b.zeroedCardsCount) {
        return b.zeroedCardsCount.compareTo(a.zeroedCardsCount);
      }
      // 3. Minimize leftover balance so remaining card is as close to 0,00 zł as possible.
      if (a.totalRemainingOnUsedCardsGrosze !=
          b.totalRemainingOnUsedCardsGrosze) {
        return a.totalRemainingOnUsedCardsGrosze
            .compareTo(b.totalRemainingOnUsedCardsGrosze);
      }
      // 4. Spend soonest-expiring cards first.
      if (a.earliestExpiryEpochMs != b.earliestExpiryEpochMs) {
        return a.earliestExpiryEpochMs.compareTo(b.earliestExpiryEpochMs);
      }
      // 5. Fewer cards as final tie-breaker.
      return a.steps.length.compareTo(b.steps.length);
    }

    // Both are partial coverage:
    // 2. Minimize cash left to pay (cover as much of target as possible with up to 2 cards).
    if (a.cashToPayGrosze != b.cashToPayGrosze) {
      return a.cashToPayGrosze.compareTo(b.cashToPayGrosze);
    }
    // 3. Maximize zeroed cards.
    if (a.zeroedCardsCount != b.zeroedCardsCount) {
      return b.zeroedCardsCount.compareTo(a.zeroedCardsCount);
    }
    return a.earliestExpiryEpochMs.compareTo(b.earliestExpiryEpochMs);
  }

  static int _expirySortKey(GiftCard card) {
    return card.expiresAt?.millisecondsSinceEpoch ?? 9999999999999;
  }

  static int _minInt(int a, int b) => a < b ? a : b;

  static String _buildReason({
    required int cashToPay,
    required int zeroed,
    required int cardCount,
    required int remaining,
  }) {
    if (cashToPay == 0 && remaining == 0) {
      return cardCount == 2
          ? 'Idealne trafienie! Obie karty zejdą do 0,00 zł.'
          : 'Idealne trafienie! Karta zejdzie dokładnie do 0,00 zł.';
    }
    if (cashToPay == 0 && zeroed == 1 && cardCount == 2) {
      return '1. karta zejdzie do 0,00 zł, z 2. zostanie ${_fmt(remaining)}.';
    }
    if (cashToPay == 0 && cardCount == 1) {
      return 'Jedna karta pokrywa całość — zostanie ${_fmt(remaining)}.';
    }
    return cardCount == 2
        ? 'Obie karty zejdą do 0,00 zł, dopłata przy kasie: ${_fmt(cashToPay)}.'
        : 'Karta zejdzie do 0,00 zł, dopłata przy kasie: ${_fmt(cashToPay)}.';
  }

  static String _fmt(int grosze) {
    final zl = grosze ~/ 100;
    final gr = (grosze % 100).toString().padLeft(2, '0');
    return '$zl,$gr zł';
  }
}
