import 'package:zabka_wallet/data/wallet_repository.dart';
import 'package:zabka_wallet/models/card_group.dart';
import 'package:zabka_wallet/models/gift_card.dart';
import 'package:zabka_wallet/models/promo_code.dart';

class InMemoryWalletRepository implements WalletRepository {
  int _nextPromoId = 1;
  int _nextCardId = 1;
  int _nextGroupId = 1;

  final List<PromoCode> _promos = [];
  final List<GiftCard> _cards = [];
  final List<CardGroup> _groups = [];

  @override
  Future<void> close() async {}

  @override
  Future<List<PromoCode>> getAllPromoCodes() async =>
      List.unmodifiable(_promos);

  @override
  Future<PromoCode?> getPromoCodeByCode(String code) async {
    final cleaned = code.trim();
    for (final p in _promos) {
      if (p.code == cleaned) return p;
    }
    return null;
  }

  @override
  Future<BatchPromoImportResult> insertPromoCodesBatch({
    required PromoCampaign campaign,
    required List<String> codes,
    String? accessPin,
  }) async {
    var added = 0;
    var reassigned = 0;
    var skipped = 0;
    final now = DateTime.now();
    for (final raw in codes) {
      final c = raw.trim();
      if (c.isEmpty) continue;
      final existingIdx = _promos.indexWhere((p) => p.code == c);
      if (existingIdx >= 0) {
        final current = _promos[existingIdx];
        if (current.canMoveTo(campaign)) {
          _promos[existingIdx] = current.copyWith(
            campaign: campaign,
            status: PromoCodeStatus.pending,
            clearLastError: true,
            accessPin: accessPin ?? current.accessPin,
            updatedAt: now,
          );
          reassigned++;
        } else {
          skipped++;
        }
        continue;
      }
      _promos.add(
        PromoCode(
          id: _nextPromoId++,
          campaign: campaign,
          code: c,
          accessPin: accessPin,
          createdAt: now,
          updatedAt: now,
        ),
      );
      added++;
    }
    return BatchPromoImportResult(
      added: added,
      reassigned: reassigned,
      skipped: skipped,
    );
  }

  @override
  Future<void> changePromoCodeCampaign({
    required int id,
    required PromoCampaign newCampaign,
  }) async {
    final idx = _promos.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      _promos[idx] = _promos[idx].copyWith(
        campaign: newCampaign,
        status: PromoCodeStatus.pending,
        clearLastError: true,
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  Future<PromoCode> upsertPromoCode(PromoCode promoCode) async {
    final idx = _promos.indexWhere((p) => p.code == promoCode.code);
    if (idx < 0) {
      final created = promoCode.copyWith(id: _nextPromoId++);
      _promos.add(created);
      return created;
    }
    final existing = _promos[idx];
    final updated = existing.copyWith(
      campaign: promoCode.campaign,
      accessPin: promoCode.accessPin ?? existing.accessPin,
      status: promoCode.status,
      redeemedAt: promoCode.redeemedAt ?? existing.redeemedAt,
      lastError: promoCode.lastError,
      updatedAt: DateTime.now(),
    );
    _promos[idx] = updated;
    return updated;
  }

  @override
  Future<void> updatePromoCodeAccessPin(int id, String accessPin) async {
    final idx = _promos.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      _promos[idx] = _promos[idx].copyWith(accessPin: accessPin);
    }
  }

  @override
  Future<void> updatePromoCodeStatus({
    required int id,
    required PromoCodeStatus status,
    String? lastError,
    DateTime? redeemedAt,
    Set<PromoCampaign>? failedCampaigns,
  }) async {
    final idx = _promos.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      _promos[idx] = _promos[idx].copyWith(
        status: status,
        lastError: lastError,
        clearLastError: lastError == null,
        redeemedAt: redeemedAt,
        failedCampaigns: failedCampaigns,
      );
    }
  }

  @override
  Future<int> deleteExhaustedPromoCodes() async {
    final before = _promos.length;
    _promos.removeWhere((p) => p.status == PromoCodeStatus.exhausted);
    return before - _promos.length;
  }

  @override
  Future<void> deletePromoCode(int id) async {
    _promos.removeWhere((p) => p.id == id);
  }

  @override
  Future<List<GiftCard>> getAllGiftCards() async => List.unmodifiable(_cards);

  @override
  Future<GiftCard?> getGiftCardByNumber(String cardNumber) async {
    final hasLetters = RegExp(r'[A-Za-z]').hasMatch(cardNumber);
    final norm = GiftCard.normalizeIdentifier(
      cardNumber,
      hasLetters ? CardKind.voucher : CardKind.giftCard,
    );
    for (final c in _cards) {
      if (c.cardNumber == norm) return c;
    }
    return null;
  }

  @override
  Future<GiftCard> upsertGiftCard(GiftCard card) async {
    final norm = GiftCard.normalizeIdentifier(card.cardNumber, card.cardKind);
    final normPin = GiftCard.normalizePin(card.pin, card.cardKind);
    final idx = _cards.indexWhere((c) => c.cardNumber == norm);
    if (idx < 0) {
      final created = card.copyWith(
        id: _nextCardId++,
        cardNumber: norm,
        pin: normPin,
        needsRefresh: card.isVoucher ? false : card.needsRefresh,
      );
      _cards.add(created);
      return created;
    }
    final existing = _cards[idx];
    final resolvedKind = existing.isVoucher || card.isVoucher
        ? CardKind.voucher
        : CardKind.giftCard;
    final merged = existing.copyWith(
      cardKind: resolvedKind,
      pin: resolvedKind == CardKind.voucher
          ? ''
          : (normPin.isNotEmpty ? normPin : existing.pin),
      profileId: card.profileId ?? existing.profileId,
      productScope: card.productScope ?? existing.productScope,
      customGroup: card.customGroup ?? existing.customGroup,
      notes: card.notes ?? existing.notes,
      balanceGrosze: card.balanceGrosze ?? existing.balanceGrosze,
      balanceIsEstimated: card.balanceGrosze != null
          ? card.balanceIsEstimated
          : existing.balanceIsEstimated,
      expiresAt: card.expiresAt ?? existing.expiresAt,
      expiresAtRaw: card.expiresAtRaw ?? existing.expiresAtRaw,
      lastCheckedAt: card.lastCheckedAt ?? existing.lastCheckedAt,
      needsRefresh: resolvedKind == CardKind.voucher ? false : card.needsRefresh,
      isArchived: card.isArchived,
      details: card.details.isNotEmpty ? card.details : existing.details,
      events: card.events.isNotEmpty ? card.events : existing.events,
      redeemInstruction: card.redeemInstruction ?? existing.redeemInstruction,
      updatedAt: DateTime.now(),
    );
    _cards[idx] = merged;
    return merged;
  }

  @override
  Future<GiftCard> saveRedeemedCard({
    int? promoCodeId,
    String? promoCodeText,
    required GiftCard card,
  }) async {
    if (promoCodeId != null) {
      await updatePromoCodeStatus(
        id: promoCodeId,
        status: PromoCodeStatus.redeemed,
        redeemedAt: DateTime.now(),
      );
    }
    return upsertGiftCard(
      card.copyWith(
        promoCodeId: promoCodeId,
        promoCodeValue: promoCodeText ?? card.promoCodeValue,
      ),
    );
  }

  @override
  Future<void> updateGiftCardEditableFields({
    required int id,
    String? pin,
    String? productScope,
    String? customGroup,
    bool clearCustomGroup = false,
    String? notes,
    bool clearNotes = false,
    int? balanceGrosze,
    bool? balanceIsEstimated,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
    String? expiresAtRaw,
    bool clearExpiresAtRaw = false,
    String? redeemInstruction,
    bool clearRedeemInstruction = false,
    bool? needsRefresh,
    DateTime? markedUsedAt,
    bool clearMarkedUsedAt = false,
    bool? isArchived,
  }) async {
    final idx = _cards.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _cards[idx] = _cards[idx].copyWith(
      pin: pin,
      productScope: productScope,
      customGroup: customGroup,
      clearCustomGroup: clearCustomGroup,
      notes: notes,
      clearNotes: clearNotes,
      balanceGrosze: balanceGrosze,
      balanceIsEstimated: balanceIsEstimated,
      expiresAt: expiresAt,
      clearExpiresAt: clearExpiresAt,
      expiresAtRaw: expiresAtRaw,
      clearExpiresAtRaw: clearExpiresAtRaw,
      redeemInstruction: redeemInstruction,
      clearRedeemInstruction: clearRedeemInstruction,
      needsRefresh: needsRefresh,
      markedUsedAt: markedUsedAt,
      clearMarkedUsedAt: clearMarkedUsedAt,
      isArchived: isArchived,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> updateCardBalanceResult({
    required String cardNumber,
    required int? balanceGrosze,
    required String? profileId,
    required DateTime? expiresAt,
    required String? expiresAtRaw,
    required List<CardDetailEntry> details,
    required List<CardOperationEvent> events,
    bool autoArchiveIfDepleted = false,
  }) async {
    final norm = cardNumber.replaceAll(RegExp(r'\D'), '');
    final idx = _cards.indexWhere((c) => c.cardNumber == norm);
    if (idx < 0) return;
    final shouldAutoArchive =
        autoArchiveIfDepleted && balanceGrosze != null && balanceGrosze <= 0;
    _cards[idx] = _cards[idx].copyWith(
      balanceGrosze: balanceGrosze ?? _cards[idx].balanceGrosze,
      balanceIsEstimated: false,
      profileId: profileId ?? _cards[idx].profileId,
      expiresAt: expiresAt ?? _cards[idx].expiresAt,
      expiresAtRaw: expiresAtRaw ?? _cards[idx].expiresAtRaw,
      lastCheckedAt: DateTime.now(),
      needsRefresh: false,
      isArchived: shouldAutoArchive ? true : _cards[idx].isArchived,
      details: details.isNotEmpty ? details : _cards[idx].details,
      events: events.isNotEmpty ? events : _cards[idx].events,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> permanentlyDeleteGiftCard(int id) async {
    _cards.removeWhere((c) => c.id == id);
  }

  @override
  Future<List<CardGroup>> getAllGroups() async => List.unmodifiable(_groups);

  @override
  Future<CardGroup> upsertGroup(String name, int colorValue) async {
    final idx = _groups.indexWhere((g) => g.name == name.trim());
    if (idx >= 0) {
      final updated = CardGroup(
        id: _groups[idx].id,
        name: name.trim(),
        colorValue: colorValue,
        createdAt: _groups[idx].createdAt,
      );
      _groups[idx] = updated;
      return updated;
    }
    final created = CardGroup(
      id: _nextGroupId++,
      name: name.trim(),
      colorValue: colorValue,
      createdAt: DateTime.now(),
    );
    _groups.add(created);
    return created;
  }

  @override
  Future<void> deleteGroup(String name) async {
    _groups.removeWhere((g) => g.name == name);
  }

  @override
  Future<MergeImportStats> mergeBackupData({
    required List<CardGroup> groups,
    required List<PromoCode> promoCodes,
    required List<GiftCard> cards,
  }) async {
    var groupsAdded = 0;
    var promoCodesAdded = 0;
    var cardsAdded = 0;

    for (final g in groups) {
      if (!_groups.any((x) => x.name == g.name)) {
        await upsertGroup(g.name, g.colorValue);
        groupsAdded++;
      }
    }
    for (final p in promoCodes) {
      if (!_promos.any((x) => x.code == p.code)) {
        await upsertPromoCode(p);
        promoCodesAdded++;
      }
    }
    for (final c in cards) {
      final norm = GiftCard.normalizeIdentifier(c.cardNumber, c.cardKind);
      if (!_cards.any((x) => x.cardNumber == norm)) {
        await upsertGiftCard(c);
        cardsAdded++;
      }
    }
    return MergeImportStats(
      cardsAdded: cardsAdded,
      cardsUpdated: 0,
      promoCodesAdded: promoCodesAdded,
      promoCodesUpdated: 0,
      groupsAdded: groupsAdded,
    );
  }
}
