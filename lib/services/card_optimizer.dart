import '../data/promo_product_catalog.dart';
import '../models/gift_card.dart';

class CardSpendStep {
  const CardSpendStep({
    required this.card,
    required this.amountUsedGrosze,
    required this.remainingAfterGrosze,
    this.forfeitedGrosze = 0,
    int? startingBalanceGrosze,
    this.isReusedFromPreviousTx = false,
    this.transactionIndex,
    this.totalTransactions,
    this.transactionTargetGrosze,
    this.stepInTransaction,
    this.stepsInTransaction,
  }) : startingBalanceGrosze =
            startingBalanceGrosze ??
            (amountUsedGrosze + remainingAfterGrosze + forfeitedGrosze);

  final GiftCard card;
  final int amountUsedGrosze;
  final int remainingAfterGrosze;

  /// Unspent portion forfeited on a single-use voucher when target < nominal.
  final int forfeitedGrosze;

  /// Balance on this card right before this step is scanned.
  /// Differs from [card.balanceGrosze] if the card was already partially spent
  /// in an earlier transaction of the same multi-transaction plan.
  final int startingBalanceGrosze;
  final bool isReusedFromPreviousTx;

  /// 1-based index of the transaction in a multi-transaction plan (null for single-tx).
  final int? transactionIndex;
  final int? totalTransactions;
  final int? transactionTargetGrosze;

  /// 1-based index of this card within its transaction.
  final int? stepInTransaction;
  final int? stepsInTransaction;

  bool get willZeroOut => remainingAfterGrosze == 0;

  CardSpendStep copyWith({
    int? transactionIndex,
    int? totalTransactions,
    int? transactionTargetGrosze,
    int? stepInTransaction,
    int? stepsInTransaction,
  }) {
    return CardSpendStep(
      card: card,
      amountUsedGrosze: amountUsedGrosze,
      remainingAfterGrosze: remainingAfterGrosze,
      forfeitedGrosze: forfeitedGrosze,
      startingBalanceGrosze: startingBalanceGrosze,
      isReusedFromPreviousTx: isReusedFromPreviousTx,
      transactionIndex: transactionIndex ?? this.transactionIndex,
      totalTransactions: totalTransactions ?? this.totalTransactions,
      transactionTargetGrosze:
          transactionTargetGrosze ?? this.transactionTargetGrosze,
      stepInTransaction: stepInTransaction ?? this.stepInTransaction,
      stepsInTransaction: stepsInTransaction ?? this.stepsInTransaction,
    );
  }
}

class CardPaymentPlan {
  const CardPaymentPlan({
    required this.steps,
    required this.targetGrosze,
    required this.totalCoveredGrosze,
    required this.cashToPayGrosze,
    required this.zeroedCardsCount,
    required this.totalRemainingOnUsedCardsGrosze,
    this.totalForfeitedGrosze = 0,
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
  final int totalForfeitedGrosze;
  final int earliestExpiryEpochMs;
  final String summaryReason;

  bool get coversFully => cashToPayGrosze == 0;
  bool get isExactMatch =>
      cashToPayGrosze == 0 &&
      totalRemainingOnUsedCardsGrosze == 0 &&
      totalForfeitedGrosze == 0;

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

class MultiTransactionPlan {
  const MultiTransactionPlan({
    required this.transactions,
    required this.totalTargetGrosze,
    required this.totalCoveredGrosze,
    required this.totalCashToPayGrosze,
    required this.zeroedCardsCount,
    required this.uniqueCardsUsedCount,
    required this.reusedCardsCount,
    required this.totalRemainingOnUsedCardsGrosze,
    this.totalForfeitedGrosze = 0,
    required this.earliestExpiryEpochMs,
    required this.summaryReason,
  });

  final List<CardPaymentPlan> transactions;
  final int totalTargetGrosze;
  final int totalCoveredGrosze;
  final int totalCashToPayGrosze;
  final int zeroedCardsCount;
  final int uniqueCardsUsedCount;
  final int reusedCardsCount;
  final int totalRemainingOnUsedCardsGrosze;
  final int totalForfeitedGrosze;
  final int earliestExpiryEpochMs;
  final String summaryReason;

  bool get coversFully => totalCashToPayGrosze == 0;
  bool get isExactMatch =>
      totalCashToPayGrosze == 0 &&
      totalRemainingOnUsedCardsGrosze == 0 &&
      totalForfeitedGrosze == 0;
  int get totalStepsCount =>
      transactions.fold<int>(0, (acc, tx) => acc + tx.steps.length);

  /// All card scan steps in exact checkout order across all transactions,
  /// annotated with transaction metadata for CheckoutScreen.
  List<CardSpendStep> get flattenedSteps {
    final totalTx = transactions.length;
    final out = <CardSpendStep>[];
    for (var txIdx = 0; txIdx < totalTx; txIdx++) {
      final tx = transactions[txIdx];
      for (var stepIdx = 0; stepIdx < tx.steps.length; stepIdx++) {
        out.add(
          tx.steps[stepIdx].copyWith(
            transactionIndex: txIdx + 1,
            totalTransactions: totalTx,
            transactionTargetGrosze: tx.targetGrosze,
            stepInTransaction: stepIdx + 1,
            stepsInTransaction: tx.steps.length,
          ),
        );
      }
    }
    return out;
  }

  /// Annotated steps for a single transaction (0-based [txIndex]).
  List<CardSpendStep> stepsForTransaction(int txIndex) {
    final tx = transactions[txIndex];
    final totalTx = transactions.length;
    return [
      for (var stepIdx = 0; stepIdx < tx.steps.length; stepIdx++)
        tx.steps[stepIdx].copyWith(
          transactionIndex: txIndex + 1,
          totalTransactions: totalTx,
          transactionTargetGrosze: tx.targetGrosze,
          stepInTransaction: stepIdx + 1,
          stepsInTransaction: tx.steps.length,
        ),
    ];
  }

  List<GiftCard> get orderedCards =>
      flattenedSteps.map((s) => s.card).toList();
}

class MultiTransactionOptimizationResult {
  const MultiTransactionOptimizationResult({
    required this.plans,
    required this.eligibleCount,
    required this.unknownBalanceCount,
    required this.totalAvailableGrosze,
  });

  final List<MultiTransactionPlan> plans;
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

    // 1-card plans (works for both gift cards and single-use vouchers)
    for (final card in pricedCards) {
      final bal = card.balanceGrosze!;
      final used = bal >= targetGrosze ? targetGrosze : bal;
      final forfeited = card.isSingleUse ? (bal - used) : 0;
      final rem = card.isSingleUse ? 0 : (bal - used);
      final cash = targetGrosze - used;
      final zeroed = rem == 0 ? 1 : 0;

      candidates.add(
        CardPaymentPlan(
          steps: [
            CardSpendStep(
              card: card,
              amountUsedGrosze: used,
              remainingAfterGrosze: rem,
              forfeitedGrosze: forfeited,
            ),
          ],
          targetGrosze: targetGrosze,
          totalCoveredGrosze: used,
          cashToPayGrosze: cash,
          zeroedCardsCount: zeroed,
          totalRemainingOnUsedCardsGrosze: rem,
          totalForfeitedGrosze: forfeited,
          earliestExpiryEpochMs: _expirySortKey(card),
          summaryReason: _buildReason(
            cashToPay: cash,
            zeroed: zeroed,
            cardCount: 1,
            remaining: rem,
            forfeited: forfeited,
            isVoucher: card.isVoucher,
          ),
        ),
      );
    }

    // 2-card plans (max 2 gift cards per transaction; single-use vouchers are not stacked)
    for (var i = 0; i < pricedCards.length; i++) {
      if (pricedCards[i].isSingleUse) continue;
      for (var j = i + 1; j < pricedCards.length; j++) {
        if (pricedCards[j].isSingleUse) continue;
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

  /// Optimizes a sequence of [targetAmountsGrosze] consecutive transactions
  /// (each respecting Żabka's max 2 cards/tx limit).
  ///
  /// Cards partially spent in an earlier transaction carry their remaining virtual
  /// balance into subsequent transactions, allowing optimal draining to 0,00 zł
  /// across back-to-back purchases.
  static MultiTransactionOptimizationResult optimizeMultipleTransactions({
    required List<GiftCard> eligibleCards,
    required List<int> targetAmountsGrosze,
    int maxResults = 5,
  }) {
    final targets = targetAmountsGrosze.where((v) => v > 0).toList();
    final unknownCount =
        eligibleCards.where((c) => c.balanceGrosze == null).length;
    final pricedCards = eligibleCards
        .where((c) => c.balanceGrosze != null && c.balanceGrosze! > 0)
        .toList();
    final totalAvailable =
        pricedCards.fold<int>(0, (acc, c) => acc + c.balanceGrosze!);

    if (targets.isEmpty || pricedCards.isEmpty) {
      return MultiTransactionOptimizationResult(
        plans: const [],
        eligibleCount: eligibleCards.length,
        unknownBalanceCount: unknownCount,
        totalAvailableGrosze: totalAvailable,
      );
    }

    if (targets.length == 1) {
      final single = optimize(
        eligibleCards: eligibleCards,
        targetGrosze: targets.first,
        maxResults: maxResults,
      );
      return MultiTransactionOptimizationResult(
        plans: single.plans.map((p) {
          return MultiTransactionPlan(
            transactions: [p],
            totalTargetGrosze: p.targetGrosze,
            totalCoveredGrosze: p.totalCoveredGrosze,
            totalCashToPayGrosze: p.cashToPayGrosze,
            zeroedCardsCount: p.zeroedCardsCount,
            uniqueCardsUsedCount: p.steps.length,
            reusedCardsCount: 0,
            totalRemainingOnUsedCardsGrosze: p.totalRemainingOnUsedCardsGrosze,
            totalForfeitedGrosze: p.totalForfeitedGrosze,
            earliestExpiryEpochMs: p.earliestExpiryEpochMs,
            summaryReason: p.summaryReason,
          );
        }).toList(),
        eligibleCount: single.eligibleCount,
        unknownBalanceCount: single.unknownBalanceCount,
        totalAvailableGrosze: single.totalAvailableGrosze,
      );
    }

    // Canonical card order: earliest expiry first, then lower balance, then id.
    pricedCards.sort((a, b) {
      final expCmp = _expirySortKey(a).compareTo(_expirySortKey(b));
      if (expCmp != 0) return expCmp;
      final balCmp = (a.balanceGrosze ?? 0).compareTo(b.balanceGrosze ?? 0);
      if (balCmp != 0) return balCmp;
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });

    final cardCount = pricedCards.length;
    final initialBalances =
        pricedCards.map((c) => c.balanceGrosze!).toList(growable: false);
    final initialUseCounts = List<int>.filled(cardCount, 0);
    final expiryKeys =
        pricedCards.map(_expirySortKey).toList(growable: false);
    final isSingleUseFlags =
        pricedCards.map((c) => c.isSingleUse).toList(growable: false);

    // Precompute integer displayType IDs once to avoid repeated string/regex lookups.
    final typeNameToId = <String, int>{};
    final typeIds = List<int>.generate(cardCount, (i) {
      final t = pricedCards[i].displayType;
      return typeNameToId.putIfAbsent(t, () => typeNameToId.length);
    }, growable: false);

    var frontier = <_MultiSearchState>[
      _MultiSearchState(
        balances: initialBalances,
        useCounts: initialUseCounts,
        moves: const [],
        totalCash: 0,
        totalCovered: 0,
        totalForfeited: 0,
        totalSteps: 0,
        zeroedCount: 0,
        uniqueUsedCount: 0,
        reusedCardsCount: 0,
        remainingOnUsed: 0,
        earliestExpiry: 9999999999999,
        lastTxCardCount: 0,
      ),
    ];

    const maxBeamWidth = 75;
    final finalCandidates = <_MultiSearchState>[];

    for (var txIdx = 0; txIdx < targets.length; txIdx++) {
      final target = targets[txIdx];
      final remainingTargetsSum = targets
          .sublist(txIdx)
          .fold<int>(0, (acc, v) => acc + v);
      final isLastTx = txIdx == targets.length - 1;
      final futureTargets =
          isLastTx ? const <int>[] : targets.sublist(txIdx + 1);

      final nextStates = isLastTx ? finalCandidates : <_MultiSearchState>[];

      for (final state in frontier) {
        // Group positive-balance cards by integer key (balance, alreadyUsed, typeId).
        final groupLists = <int, List<int>>{};
        var stateAvailable = 0;
        for (var i = 0; i < cardCount; i++) {
          final bal = state.balances[i];
          if (bal <= 0) continue;
          stateAvailable += bal;
          final key = (bal << 11) |
              ((isSingleUseFlags[i] ? 1 : 0) << 10) |
              ((state.useCounts[i] > 0 ? 1 : 0) << 9) |
              (typeIds[i] & 0x1FF);
          groupLists.putIfAbsent(key, () => []).add(i);
        }

        final groups = groupLists.values.toList(growable: false);

        // 0-card move: only when no positive cards remain, or when remaining wallet
        // cannot cover all remaining transactions.
        if (groups.isEmpty || stateAvailable < remainingTargetsSum) {
          nextStates.add(
            _MultiSearchState(
              balances: state.balances,
              useCounts: state.useCounts,
              moves: [
                ...state.moves,
                _TxMove.zero(target: target),
              ],
              totalCash: state.totalCash + target,
              totalCovered: state.totalCovered,
              totalForfeited: state.totalForfeited,
              totalSteps: state.totalSteps,
              zeroedCount: state.zeroedCount,
              uniqueUsedCount: state.uniqueUsedCount,
              reusedCardsCount: state.reusedCardsCount,
              remainingOnUsed: state.remainingOnUsed,
              earliestExpiry: state.earliestExpiry,
              lastTxCardCount: 0,
            ),
          );
        }

        // 1-card moves (first representative from each equivalence group)
        for (final group in groups) {
          nextStates.add(
            _applySingleCardTx(
              state: state,
              expiryKeys: expiryKeys,
              isSingleUse: isSingleUseFlags[group.first],
              cardIdx: group.first,
              target: target,
              allocateNextArrays: !isLastTx,
            ),
          );
        }

        // 2-card moves: pairs across non-voucher groups + pairs within same group (if >= 2 cards)
        for (var g1 = 0; g1 < groups.length; g1++) {
          final groupA = groups[g1];
          if (isSingleUseFlags[groupA.first]) continue;

          // Same-group pair
          if (groupA.length >= 2) {
            final next = _applyTwoCardTx(
              state: state,
              expiryKeys: expiryKeys,
              idxA: groupA[0],
              idxB: groupA[1],
              target: target,
              allocateNextArrays: !isLastTx,
            );
            if (next != null) nextStates.add(next);
          }

          // Cross-group pairs
          for (var g2 = g1 + 1; g2 < groups.length; g2++) {
            if (isSingleUseFlags[groups[g2].first]) continue;
            final next = _applyTwoCardTx(
              state: state,
              expiryKeys: expiryKeys,
              idxA: groupA.first,
              idxB: groups[g2].first,
              target: target,
              allocateNextArrays: !isLastTx,
            );
            if (next != null) nextStates.add(next);
          }
        }
      }

      if (isLastTx) break;

      // Prune & deduplicate intermediate frontier so deeper tx counts stay fast.
      frontier = _pruneIntermediateFrontier(
        states: nextStates,
        futureTargets: futureTargets,
        beamWidth: maxBeamWidth,
      );
    }

    finalCandidates.sort(_compareFinalStates);

    final totalTarget = targets.fold<int>(0, (acc, v) => acc + v);
    final deduped = <MultiTransactionPlan>[];
    final seenSignatures = <String>{};
    for (final state in finalCandidates) {
      final sig = state.moves.map((m) {
        if (m.cardCount == 0) return 'CASH:${m.cash}';
        if (m.cardCount == 1) {
          return '${typeIds[m.idx1]}:${m.start1}->${m.rem1}${m.reused1 ? '*' : ''}';
        }
        return '${typeIds[m.idx1]}:${m.start1}->0${m.reused1 ? '*' : ''}+'
            '${typeIds[m.idx2]}:${m.start2}->${m.rem2}${m.reused2 ? '*' : ''}';
      }).join('|');

      if (deduped.isEmpty || seenSignatures.add(sig)) {
        deduped.add(
          _materializeMultiPlan(
            state: state,
            cards: pricedCards,
            expiryKeys: expiryKeys,
            totalTarget: totalTarget,
          ),
        );
        seenSignatures.add(sig);
      }
      if (deduped.length >= maxResults) break;
    }

    return MultiTransactionOptimizationResult(
      plans: deduped,
      eligibleCount: eligibleCards.length,
      unknownBalanceCount: unknownCount,
      totalAvailableGrosze: totalAvailable,
    );
  }

  static _MultiSearchState _applySingleCardTx({
    required _MultiSearchState state,
    required List<int> expiryKeys,
    required bool isSingleUse,
    required int cardIdx,
    required int target,
    required bool allocateNextArrays,
  }) {
    final startBal = state.balances[cardIdx];
    final used = startBal >= target ? target : startBal;
    final forfeited = isSingleUse ? (startBal - used) : 0;
    final rem = isSingleUse ? 0 : (startBal - used);
    final cash = target - used;
    final prevUses = state.useCounts[cardIdx];
    final isReused = prevUses > 0;

    var zeroed = state.zeroedCount;
    var uniqueUsed = state.uniqueUsedCount;
    var reusedCards = state.reusedCardsCount;
    var remOnUsed = state.remainingOnUsed;

    if (prevUses == 0) {
      uniqueUsed++;
      if (rem == 0) {
        zeroed++;
      } else {
        remOnUsed += rem;
      }
    } else {
      remOnUsed -= startBal;
      if (prevUses == 1) reusedCards++;
      if (rem == 0) {
        zeroed++;
      } else {
        remOnUsed += rem;
      }
    }

    List<int> nextBalances = state.balances;
    List<int> nextUseCounts = state.useCounts;
    if (allocateNextArrays) {
      nextBalances = List<int>.of(state.balances);
      nextBalances[cardIdx] = rem;
      nextUseCounts = List<int>.of(state.useCounts);
      nextUseCounts[cardIdx] = prevUses + 1;
    }

    return _MultiSearchState(
      balances: nextBalances,
      useCounts: nextUseCounts,
      moves: [
        ...state.moves,
        _TxMove.one(
          target: target,
          idx1: cardIdx,
          start1: startBal,
          used1: used,
          rem1: rem,
          forfeited1: forfeited,
          reused1: isReused,
          cash: cash,
        ),
      ],
      totalCash: state.totalCash + cash,
      totalCovered: state.totalCovered + used,
      totalForfeited: state.totalForfeited + forfeited,
      totalSteps: state.totalSteps + 1,
      zeroedCount: zeroed,
      uniqueUsedCount: uniqueUsed,
      reusedCardsCount: reusedCards,
      remainingOnUsed: remOnUsed,
      earliestExpiry: _minInt(state.earliestExpiry, expiryKeys[cardIdx]),
      lastTxCardCount: 1,
    );
  }

  static _MultiSearchState? _applyTwoCardTx({
    required _MultiSearchState state,
    required List<int> expiryKeys,
    required int idxA,
    required int idxB,
    required int target,
    required bool allocateNextArrays,
  }) {
    final balA = state.balances[idxA];
    final balB = state.balances[idxB];

    final aFirst = balA != balB
        ? balA < balB
        : expiryKeys[idxA] <= expiryKeys[idxB];
    final firstIdx = aFirst ? idxA : idxB;
    final secondIdx = aFirst ? idxB : idxA;

    final bal1 = state.balances[firstIdx];
    final bal2 = state.balances[secondIdx];

    // Skip redundant pairs where the first card alone already covers the target.
    if (bal1 >= target) return null;

    final used1 = bal1; // Always drains card 1 to 0,00 zł.
    final remainingTarget = target - used1;
    final used2 = bal2 >= remainingTarget ? remainingTarget : bal2;
    final rem2 = bal2 - used2;
    final totalCovered = used1 + used2;
    final cash = target - totalCovered;

    final prevUses1 = state.useCounts[firstIdx];
    final prevUses2 = state.useCounts[secondIdx];

    var zeroed = state.zeroedCount;
    var uniqueUsed = state.uniqueUsedCount;
    var reusedCards = state.reusedCardsCount;
    var remOnUsed = state.remainingOnUsed;

    // Card 1 always drains to 0
    if (prevUses1 == 0) {
      uniqueUsed++;
      zeroed++;
    } else {
      remOnUsed -= bal1;
      if (prevUses1 == 1) reusedCards++;
      zeroed++;
    }

    // Card 2 ends at rem2
    if (prevUses2 == 0) {
      uniqueUsed++;
      if (rem2 == 0) {
        zeroed++;
      } else {
        remOnUsed += rem2;
      }
    } else {
      remOnUsed -= bal2;
      if (prevUses2 == 1) reusedCards++;
      if (rem2 == 0) {
        zeroed++;
      } else {
        remOnUsed += rem2;
      }
    }

    List<int> nextBalances = state.balances;
    List<int> nextUseCounts = state.useCounts;
    if (allocateNextArrays) {
      nextBalances = List<int>.of(state.balances);
      nextBalances[firstIdx] = 0;
      nextBalances[secondIdx] = rem2;
      nextUseCounts = List<int>.of(state.useCounts);
      nextUseCounts[firstIdx] = prevUses1 + 1;
      nextUseCounts[secondIdx] = prevUses2 + 1;
    }

    final txExpiry = _minInt(expiryKeys[firstIdx], expiryKeys[secondIdx]);

    return _MultiSearchState(
      balances: nextBalances,
      useCounts: nextUseCounts,
      moves: [
        ...state.moves,
        _TxMove.two(
          target: target,
          idx1: firstIdx,
          start1: bal1,
          used1: used1,
          reused1: prevUses1 > 0,
          idx2: secondIdx,
          start2: bal2,
          used2: used2,
          rem2: rem2,
          reused2: prevUses2 > 0,
          cash: cash,
        ),
      ],
      totalCash: state.totalCash + cash,
      totalCovered: state.totalCovered + totalCovered,
      totalForfeited: state.totalForfeited,
      totalSteps: state.totalSteps + 2,
      zeroedCount: zeroed,
      uniqueUsedCount: uniqueUsed,
      reusedCardsCount: reusedCards,
      remainingOnUsed: remOnUsed,
      earliestExpiry: _minInt(state.earliestExpiry, txExpiry),
      lastTxCardCount: 2,
    );
  }

  static List<_MultiSearchState> _pruneIntermediateFrontier({
    required List<_MultiSearchState> states,
    required List<int> futureTargets,
    required int beamWidth,
  }) {
    if (states.length <= 1) return states;

    // Precompute heuristic scores once per state instead of inside sort comparators.
    final scored = <({
      _MultiSearchState state,
      int heuristicScore,
    })>[
      for (final s in states)
        (
          state: s,
          heuristicScore:
              s.zeroedCount * 2 + _futureCompatibilityScore(s, futureTargets),
        ),
    ];

    // Deduplicate states leaving the same positive (balance, touched) multiset + cash + zeroed.
    final bestByKey = <int, ({_MultiSearchState state, int heuristicScore})>{};
    for (final entry in scored) {
      final s = entry.state;
      final tokens = <int>[];
      for (var i = 0; i < s.balances.length; i++) {
        final b = s.balances[i];
        if (b > 0) {
          tokens.add((b << 1) | (s.useCounts[i] > 0 ? 1 : 0));
        }
      }
      tokens.sort();
      final hash = Object.hash(
        s.totalCash,
        s.zeroedCount,
        s.remainingOnUsed,
        Object.hashAll(tokens),
      );
      final existing = bestByKey[hash];
      if (existing == null || _compareScored(entry, existing) < 0) {
        bestByKey[hash] = entry;
      }
    }

    final unique = bestByKey.values.toList();
    if (unique.length <= beamWidth) {
      return unique.map((e) => e.state).toList(growable: false);
    }

    unique.sort(_compareScored);

    // Preserve a generous slice of 1-card partial states (which often unlock exact
    // multi-tx reuse!) alongside the best overall states.
    final kept = <_MultiSearchState>[];
    final keptSet = <_MultiSearchState>{};

    final singleCardQuota = beamWidth ~/ 3;
    var singleAdded = 0;
    for (final entry in unique) {
      if (entry.state.lastTxCardCount == 1 && singleAdded < singleCardQuota) {
        kept.add(entry.state);
        keptSet.add(entry.state);
        singleAdded++;
      }
    }

    for (final entry in unique) {
      if (kept.length >= beamWidth) break;
      if (keptSet.add(entry.state)) {
        kept.add(entry.state);
      }
    }
    return kept;
  }

  static int _compareScored(
    ({_MultiSearchState state, int heuristicScore}) a,
    ({_MultiSearchState state, int heuristicScore}) b,
  ) {
    if (a.state.totalCash != b.state.totalCash) {
      return a.state.totalCash.compareTo(b.state.totalCash);
    }
    if (a.state.totalForfeited != b.state.totalForfeited) {
      return a.state.totalForfeited.compareTo(b.state.totalForfeited);
    }
    if (a.heuristicScore != b.heuristicScore) {
      return b.heuristicScore.compareTo(a.heuristicScore);
    }
    if (a.state.remainingOnUsed != b.state.remainingOnUsed) {
      return a.state.remainingOnUsed.compareTo(b.state.remainingOnUsed);
    }
    if (a.state.earliestExpiry != b.state.earliestExpiry) {
      return a.state.earliestExpiry.compareTo(b.state.earliestExpiry);
    }
    return a.state.totalSteps.compareTo(b.state.totalSteps);
  }

  static int _compareFinalStates(_MultiSearchState a, _MultiSearchState b) {
    if (a.totalCash != b.totalCash) {
      return a.totalCash.compareTo(b.totalCash);
    }
    if (a.totalForfeited != b.totalForfeited) {
      return a.totalForfeited.compareTo(b.totalForfeited);
    }
    if (a.zeroedCount != b.zeroedCount) {
      return b.zeroedCount.compareTo(a.zeroedCount);
    }
    if (a.remainingOnUsed != b.remainingOnUsed) {
      return a.remainingOnUsed.compareTo(b.remainingOnUsed);
    }
    if (a.earliestExpiry != b.earliestExpiry) {
      return a.earliestExpiry.compareTo(b.earliestExpiry);
    }
    if (a.totalSteps != b.totalSteps) {
      return a.totalSteps.compareTo(b.totalSteps);
    }
    return a.uniqueUsedCount.compareTo(b.uniqueUsedCount);
  }

  /// Small heuristic bonus when a partially-spent card's leftover balance either
  /// exactly equals a future target or pairs with another available card to match it.
  static int _futureCompatibilityScore(
    _MultiSearchState state,
    List<int> futureTargets,
  ) {
    if (futureTargets.isEmpty) return 0;
    final nextTarget = futureTargets.first;
    var bonus = 0;
    for (var i = 0; i < state.balances.length; i++) {
      if (state.useCounts[i] <= 0) continue;
      final rem = state.balances[i];
      if (rem <= 0) continue;
      if (rem == nextTarget) {
        bonus += 2;
        continue;
      }
      if (rem < nextTarget) {
        final needed = nextTarget - rem;
        for (var j = 0; j < state.balances.length; j++) {
          if (i != j && state.balances[j] == needed) {
            bonus += 2;
            break;
          }
        }
      }
    }
    return bonus;
  }

  static MultiTransactionPlan _materializeMultiPlan({
    required _MultiSearchState state,
    required List<GiftCard> cards,
    required List<int> expiryKeys,
    required int totalTarget,
  }) {
    final txPlans = <CardPaymentPlan>[];
    for (final m in state.moves) {
      if (m.cardCount == 0) {
        txPlans.add(
          CardPaymentPlan(
            steps: const [],
            targetGrosze: m.target,
            totalCoveredGrosze: 0,
            cashToPayGrosze: m.cash,
            zeroedCardsCount: 0,
            totalRemainingOnUsedCardsGrosze: 0,
            earliestExpiryEpochMs: 9999999999999,
            summaryReason:
                'Brak użytych kart — dopłata przy kasie: ${_fmt(m.cash)}.',
          ),
        );
      } else if (m.cardCount == 1) {
        final zeroed = m.rem1 == 0 ? 1 : 0;
        final card = cards[m.idx1];
        txPlans.add(
          CardPaymentPlan(
            steps: [
              CardSpendStep(
                card: card,
                amountUsedGrosze: m.used1,
                remainingAfterGrosze: m.rem1,
                forfeitedGrosze: m.forfeited1,
                startingBalanceGrosze: m.start1,
                isReusedFromPreviousTx: m.reused1,
              ),
            ],
            targetGrosze: m.target,
            totalCoveredGrosze: m.used1,
            cashToPayGrosze: m.cash,
            zeroedCardsCount: zeroed,
            totalRemainingOnUsedCardsGrosze: m.rem1,
            totalForfeitedGrosze: m.forfeited1,
            earliestExpiryEpochMs: expiryKeys[m.idx1],
            summaryReason: _buildReason(
              cashToPay: m.cash,
              zeroed: zeroed,
              cardCount: 1,
              remaining: m.rem1,
              forfeited: m.forfeited1,
              isVoucher: card.isVoucher,
            ),
          ),
        );
      } else {
        final zeroed = 1 + (m.rem2 == 0 ? 1 : 0);
        txPlans.add(
          CardPaymentPlan(
            steps: [
              CardSpendStep(
                card: cards[m.idx1],
                amountUsedGrosze: m.used1,
                remainingAfterGrosze: 0,
                startingBalanceGrosze: m.start1,
                isReusedFromPreviousTx: m.reused1,
              ),
              CardSpendStep(
                card: cards[m.idx2],
                amountUsedGrosze: m.used2,
                remainingAfterGrosze: m.rem2,
                startingBalanceGrosze: m.start2,
                isReusedFromPreviousTx: m.reused2,
              ),
            ],
            targetGrosze: m.target,
            totalCoveredGrosze: m.used1 + m.used2,
            cashToPayGrosze: m.cash,
            zeroedCardsCount: zeroed,
            totalRemainingOnUsedCardsGrosze: m.rem2,
            earliestExpiryEpochMs: _minInt(
              expiryKeys[m.idx1],
              expiryKeys[m.idx2],
            ),
            summaryReason: _buildReason(
              cashToPay: m.cash,
              zeroed: zeroed,
              cardCount: 2,
              remaining: m.rem2,
            ),
          ),
        );
      }
    }

    return MultiTransactionPlan(
      transactions: txPlans,
      totalTargetGrosze: totalTarget,
      totalCoveredGrosze: state.totalCovered,
      totalCashToPayGrosze: state.totalCash,
      zeroedCardsCount: state.zeroedCount,
      uniqueCardsUsedCount: state.uniqueUsedCount,
      reusedCardsCount: state.reusedCardsCount,
      totalRemainingOnUsedCardsGrosze: state.remainingOnUsed,
      totalForfeitedGrosze: state.totalForfeited,
      earliestExpiryEpochMs: state.earliestExpiry,
      summaryReason: _buildMultiReason(
        txCount: txPlans.length,
        cashToPay: state.totalCash,
        zeroed: state.zeroedCount,
        uniqueUsed: state.uniqueUsedCount,
        reused: state.reusedCardsCount,
        remaining: state.remainingOnUsed,
        forfeited: state.totalForfeited,
      ),
    );
  }

  static String _buildMultiReason({
    required int txCount,
    required int cashToPay,
    required int zeroed,
    required int uniqueUsed,
    required int reused,
    required int remaining,
    int forfeited = 0,
  }) {
    final reusedNote = reused > 0
        ? (reused == 1
            ? ' (1 karta użyta w kolejnych zakupach)'
            : ' ($reused karty użyte w kolejnych zakupach)')
        : '';
    final forfeitedNote = forfeited > 0
        ? ' Uwaga: ${_fmt(forfeited)} z jednorazowego bonu przepada (brak reszty).'
        : '';

    if (cashToPay == 0 && remaining == 0 && forfeited == 0) {
      final txLabel = txCount >= 2 && txCount <= 4
          ? '$txCount zakupy'
          : '$txCount zakupów';
      return 'Idealne trafienie na $txLabel! ${_cardsPlural(zeroed, verb: true)} do 0,00 zł$reusedNote.';
    }
    if (cashToPay == 0 && zeroed > 0) {
      if (remaining == 0 && forfeited > 0) {
        return 'Pełne pokrycie (${_cardsPlural(zeroed, verb: true)} do 0,00 zł).$forfeitedNote';
      }
      return 'Pełne pokrycie: ${_cardsPlural(zeroed, verb: true)} do 0,00 zł, zostanie ${_fmt(remaining)}$reusedNote.$forfeitedNote';
    }
    if (cashToPay == 0) {
      return 'Pełne pokrycie na ${_cardsPlural(uniqueUsed, verb: false)} — zostanie ${_fmt(remaining)}$reusedNote.$forfeitedNote';
    }
    if (zeroed > 0) {
      return '${_cardsPlural(zeroed, verb: true)} do 0,00 zł, łączna dopłata przy kasie: ${_fmt(cashToPay)}$reusedNote.$forfeitedNote';
    }
    return 'Łączna dopłata przy kasie: ${_fmt(cashToPay)}.$forfeitedNote';
  }

  static String _cardsPlural(int count, {required bool verb}) {
    if (count == 1) return verb ? '1 karta zejdzie' : '1 karcie';
    final mod100 = count % 100;
    final mod10 = count % 10;
    final few = mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14);
    if (verb) {
      return few ? '$count karty zejdą' : '$count kart zejdzie';
    }
    return '$count kartach';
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
      // 2. Avoid forfeiting unspent change on single-use vouchers when possible.
      if (a.totalForfeitedGrosze != b.totalForfeitedGrosze) {
        return a.totalForfeitedGrosze.compareTo(b.totalForfeitedGrosze);
      }
      // 3. Maximize number of cards drained to 0,00 zł (2 > 1 > 0).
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
    int forfeited = 0,
    bool isVoucher = false,
  }) {
    if (isVoucher) {
      if (cashToPay == 0 && forfeited == 0) {
        return 'Bon pokrywa dokładnie całą kwotę.';
      }
      if (cashToPay == 0 && forfeited > 0) {
        return 'Bon pokrywa całość (przepada ${_fmt(forfeited)}).';
      }
      return 'Bon pokrywa część kwoty, dopłata: ${_fmt(cashToPay)}.';
    }
    if (cashToPay == 0 && remaining == 0) {
      return cardCount == 2
          ? 'Obie karty zejdą dokładnie do 0,00 zł.'
          : 'Karta zejdzie dokładnie do 0,00 zł.';
    }
    if (cashToPay == 0 && zeroed == 1 && cardCount == 2) {
      return '1. karta zejdzie do 0,00 zł, z 2. zostanie ${_fmt(remaining)}.';
    }
    if (cashToPay == 0 && cardCount == 1) {
      return 'Pokrywa całość, zostanie ${_fmt(remaining)}.';
    }
    return cardCount == 2
        ? 'Obie karty zejdą do 0,00 zł, dopłata: ${_fmt(cashToPay)}.'
        : 'Karta zejdzie do 0,00 zł, dopłata: ${_fmt(cashToPay)}.';
  }

  static String _fmt(int grosze) {
    final zl = grosze ~/ 100;
    final gr = (grosze % 100).toString().padLeft(2, '0');
    return '$zl,$gr zł';
  }
}

class _TxMove {
  const _TxMove.zero({required this.target})
      : cardCount = 0,
        idx1 = -1,
        start1 = 0,
        used1 = 0,
        rem1 = 0,
        forfeited1 = 0,
        reused1 = false,
        idx2 = -1,
        start2 = 0,
        used2 = 0,
        rem2 = 0,
        reused2 = false,
        cash = target;

  const _TxMove.one({
    required this.target,
    required this.idx1,
    required this.start1,
    required this.used1,
    required this.rem1,
    this.forfeited1 = 0,
    required this.reused1,
    required this.cash,
  })  : cardCount = 1,
        idx2 = -1,
        start2 = 0,
        used2 = 0,
        rem2 = 0,
        reused2 = false;

  const _TxMove.two({
    required this.target,
    required this.idx1,
    required this.start1,
    required this.used1,
    required this.reused1,
    required this.idx2,
    required this.start2,
    required this.used2,
    required this.rem2,
    required this.reused2,
    required this.cash,
  })  : cardCount = 2,
        rem1 = 0,
        forfeited1 = 0;

  final int target;
  final int cardCount;
  final int idx1;
  final int start1;
  final int used1;
  final int rem1;
  final int forfeited1;
  final bool reused1;
  final int idx2;
  final int start2;
  final int used2;
  final int rem2;
  final bool reused2;
  final int cash;
}

class _MultiSearchState {
  const _MultiSearchState({
    required this.balances,
    required this.useCounts,
    required this.moves,
    required this.totalCash,
    required this.totalCovered,
    required this.totalForfeited,
    required this.totalSteps,
    required this.zeroedCount,
    required this.uniqueUsedCount,
    required this.reusedCardsCount,
    required this.remainingOnUsed,
    required this.earliestExpiry,
    required this.lastTxCardCount,
  });

  final List<int> balances;
  final List<int> useCounts;
  final List<_TxMove> moves;
  final int totalCash;
  final int totalCovered;
  final int totalForfeited;
  final int totalSteps;
  final int zeroedCount;
  final int uniqueUsedCount;
  final int reusedCardsCount;
  final int remainingOnUsed;
  final int earliestExpiry;
  final int lastTxCardCount;
}
