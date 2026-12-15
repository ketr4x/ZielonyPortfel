import 'dart:async';

import 'package:flutter/material.dart';

import '../data/promo_product_catalog.dart';
import '../data/wallet_repository.dart';
import '../models/card_group.dart';
import '../models/gift_card.dart';
import '../models/promo_code.dart';
import '../services/backup_service.dart';
import '../services/gamingcards_api.dart';
import '../services/native_bridge.dart';
import '../services/pepsi_promo_api.dart';
import '../services/settings_service.dart';
import '../services/zabka_html_parser.dart';

enum CardFilterMode {
  active('Aktywne'),
  vouchers('Bony'),
  needsRefresh('Do odświeżenia'),
  depleted('Zużyte (0 zł)'),
  archived('Archiwum'),
  all('Wszystkie');

  const CardFilterMode(this.label);
  final String label;
}

enum CardGroupingMode {
  profileType('Typ karty'),
  customGroup('Moje grupy'),
  expiry('Ważność'),
  none('Brak');

  const CardGroupingMode(this.label);
  final String label;
}

enum CardSortMode {
  smart('Domyślne (pilne + ważność)', 'Domyślne'),
  balanceAsc('Saldo rosnąco (końcówki)', 'Saldo ↑'),
  balanceDesc('Saldo malejąco', 'Saldo ↓'),
  expiryAsc('Najbliższa ważność', 'Ważność'),
  newestDesc('Najnowsze', 'Najnowsze');

  const CardSortMode(this.label, this.shortLabel);
  final String label;
  final String shortLabel;

  static CardSortMode fromName(String raw) {
    for (final m in values) {
      if (m.name == raw) return m;
    }
    return CardSortMode.smart;
  }
}

class GamingcardsQueueState {
  const GamingcardsQueueState({
    this.isRunning = false,
    this.processed = 0,
    this.total = 0,
    this.succeeded = 0,
    this.failed = 0,
    this.currentCode,
    this.statusMessage,
    this.lockedOut = false,
    this.logs = const [],
  });

  final bool isRunning;
  final int processed;
  final int total;
  final int succeeded;
  final int failed;
  final String? currentCode;
  final String? statusMessage;
  final bool lockedOut;
  final List<String> logs;

  GamingcardsQueueState copyWith({
    bool? isRunning,
    int? processed,
    int? total,
    int? succeeded,
    int? failed,
    String? currentCode,
    bool clearCurrentCode = false,
    String? statusMessage,
    bool? lockedOut,
    List<String>? logs,
  }) {
    return GamingcardsQueueState(
      isRunning: isRunning ?? this.isRunning,
      processed: processed ?? this.processed,
      total: total ?? this.total,
      succeeded: succeeded ?? this.succeeded,
      failed: failed ?? this.failed,
      currentCode: clearCurrentCode ? null : (currentCode ?? this.currentCode),
      statusMessage: statusMessage ?? this.statusMessage,
      lockedOut: lockedOut ?? this.lockedOut,
      logs: logs ?? this.logs,
    );
  }
}

class WalletController extends ChangeNotifier {
  WalletController({
    required this.db,
    required this.settings,
    required this.backupService,
    GamingcardsApiClient? gamingcardsApi,
    PepsiPromoApiClient? pepsiPromoApi,
  })  : _gamingcardsApi = gamingcardsApi ?? GamingcardsApiClient(),
        _pepsiPromoApi = pepsiPromoApi ?? PepsiPromoApiClient();

  static const int pepsiDailyLimit = 10;
  static final DateTime pepsiPullTabRetentionUntil = DateTime(2026, 12, 30);

  final WalletRepository db;
  final SettingsService settings;
  final BackupService backupService;
  final GamingcardsApiClient _gamingcardsApi;
  final PepsiPromoApiClient _pepsiPromoApi;

  PepsiParticipationStatus? _pepsiParticipationStatus;
  PepsiParticipationStatus? get pepsiParticipationStatus =>
      _pepsiParticipationStatus;

  bool _isCheckingPepsiStatus = false;
  bool get isCheckingPepsiStatus => _isCheckingPepsiStatus;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  List<GiftCard> _cards = [];
  List<GiftCard> get cards => List.unmodifiable(_cards);

  List<PromoCode> _promoCodes = [];
  List<PromoCode> get promoCodes => List.unmodifiable(_promoCodes);

  List<CardGroup> _groups = [];
  List<CardGroup> get groups => List.unmodifiable(_groups);

  CardFilterMode _filterMode = CardFilterMode.active;
  CardFilterMode get filterMode => _filterMode;

  CardGroupingMode _groupingMode = CardGroupingMode.profileType;
  CardGroupingMode get groupingMode => _groupingMode;

  late CardSortMode _sortMode =
      CardSortMode.fromName(settings.cardSortModeName);
  CardSortMode get sortMode => _sortMode;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  late Set<String> _collapsedGroupKeys = settings.collapsedCardGroups;

  GamingcardsQueueState _gamingQueue = const GamingcardsQueueState();
  GamingcardsQueueState get gamingQueue => _gamingQueue;
  bool _cancelGamingQueue = false;

  Future<void>? _pendingBackup;
  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    await reloadAll();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> reloadAll() async {
    final results = await Future.wait([
      db.getAllGiftCards(),
      db.getAllPromoCodes(),
      db.getAllGroups(),
    ]);
    _cards = results[0] as List<GiftCard>;
    _promoCodes = results[1] as List<PromoCode>;
    _groups = results[2] as List<CardGroup>;
    notifyListeners();
  }

  // -------------------- SUMMARY METRICS --------------------

  List<GiftCard> get activeCards =>
      _cards.where((c) => !c.isArchived && !c.isDepleted).toList();

  List<GiftCard> get activeVouchers =>
      activeCards.where((c) => c.isVoucher).toList();

  List<GiftCard> get activeGiftCards =>
      activeCards.where((c) => !c.isVoucher).toList();

  /// Distinct voucher promotion names: built-in presets first, followed by any
  /// custom promotion names the user has previously added.
  List<String> get knownVoucherPromotions {
    final seen = <String>{};
    final result = <String>[];
    for (final cat in PromoCatalogId.voucherCatalogs) {
      if (seen.add(cat.title.toLowerCase())) {
        result.add(cat.title);
      }
    }
    for (final card in _cards) {
      if (!card.isVoucher) continue;
      final scope = card.productScope?.trim();
      if (scope != null && scope.isNotEmpty && seen.add(scope.toLowerCase())) {
        result.add(scope);
      }
    }
    return result;
  }

  List<GiftCard> get cardsNeedingRefresh => _cards
      .where((c) => !c.isArchived && c.supportsBalanceRefresh && c.needsRefresh)
      .toList();

  List<GiftCard> get expiringSoonActiveCards {
    final list = activeCards.where((c) => c.isExpiringSoon).toList();
    list.sort((a, b) {
      final expCmp = a.expiresAt!.compareTo(b.expiresAt!);
      if (expCmp != 0) return expCmp;
      return (a.balanceGrosze ?? 0).compareTo(b.balanceGrosze ?? 0);
    });
    return list;
  }

  int get expiringSoonBalanceGrosze => expiringSoonActiveCards.fold<int>(
        0,
        (acc, c) =>
            acc +
            (c.balanceGrosze != null && c.balanceGrosze! > 0
                ? c.balanceGrosze!
                : 0),
      );

  List<GiftCard> get unarchivedDepletedCards =>
      _cards.where((c) => !c.isArchived && c.isDepleted).toList();

  List<GiftCard> get verifiedDepletedCards => _cards
      .where(
        (c) =>
            !c.isArchived &&
            c.isDepleted &&
            !c.balanceIsEstimated &&
            !c.needsRefresh,
      )
      .toList();

  int get totalKnownActiveBalanceGrosze {
    var sum = 0;
    for (final card in activeCards) {
      if (card.balanceGrosze != null && card.balanceGrosze! > 0) {
        sum += card.balanceGrosze!;
      }
    }
    return sum;
  }

  int get unknownBalanceActiveCount =>
      activeCards.where((c) => c.balanceGrosze == null).length;

  List<PromoCode> pendingCodesFor(PromoCampaign campaign) => _promoCodes
      .where(
        (p) =>
            p.campaign == campaign &&
            !p.isExhausted &&
            !p.hasFailedOn(campaign) &&
            (p.status == PromoCodeStatus.pending ||
                p.status == PromoCodeStatus.error),
      )
      .toList();

  List<PromoCode> movableInvalidCodes({
    required PromoCampaign fromCampaign,
    required PromoCampaign toCampaign,
  }) =>
      _promoCodes
          .where(
            (p) =>
                p.id != null &&
                p.campaign == fromCampaign &&
                (p.status == PromoCodeStatus.invalid ||
                    p.status == PromoCodeStatus.error) &&
                p.canMoveTo(toCampaign),
          )
          .toList();

  List<PromoCode> get exhaustedPromoCodes =>
      _promoCodes.where((p) => p.isExhausted).toList();

  // -------------------- FILTERING & GROUPING --------------------

  void setFilterMode(CardFilterMode mode) {
    if (_filterMode == mode) return;
    _filterMode = mode;
    notifyListeners();
  }

  void setGroupingMode(CardGroupingMode mode) {
    if (_groupingMode == mode) return;
    _groupingMode = mode;
    notifyListeners();
  }

  Future<void> setSortMode(CardSortMode mode) async {
    if (_sortMode == mode) return;
    _sortMode = mode;
    notifyListeners();
    await settings.setCardSortModeName(mode.name);
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  String _collapseStorageKey(String groupName) =>
      '${_groupingMode.name}::$groupName';

  /// Returns true when [groupName] should be rendered collapsed.
  /// While a search query is active, groups temporarily expand so matches are never hidden.
  bool isGroupCollapsed(String groupName) {
    if (_searchQuery.trim().isNotEmpty) return false;
    return _collapsedGroupKeys.contains(_collapseStorageKey(groupName));
  }

  bool areAllGroupsCollapsed(Iterable<String> groupNames) {
    final names = groupNames.toList();
    if (names.isEmpty) return false;
    return names.every(isGroupCollapsed);
  }

  int collapsedCountIn(Iterable<String> groupNames) =>
      groupNames.where(isGroupCollapsed).length;

  Future<void> toggleGroupCollapsed(String groupName) async {
    final key = _collapseStorageKey(groupName);
    final next = Set<String>.of(_collapsedGroupKeys);
    if (!next.remove(key)) {
      next.add(key);
    }
    _collapsedGroupKeys = next;
    notifyListeners();
    await settings.setCollapsedCardGroups(next);
  }

  Future<void> setAllGroupsCollapsed(
    Iterable<String> groupNames,
    bool collapsed,
  ) async {
    final next = Set<String>.of(_collapsedGroupKeys);
    for (final name in groupNames) {
      final key = _collapseStorageKey(name);
      if (collapsed) {
        next.add(key);
      } else {
        next.remove(key);
      }
    }
    _collapsedGroupKeys = next;
    notifyListeners();
    await settings.setCollapsedCardGroups(next);
  }

  List<GiftCard> get filteredCards {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _cards.where((card) {
      switch (_filterMode) {
        case CardFilterMode.active:
          if (card.isArchived || card.isDepleted) return false;
          break;
        case CardFilterMode.vouchers:
          if (card.isArchived || card.isDepleted || !card.isVoucher) {
            return false;
          }
          break;
        case CardFilterMode.needsRefresh:
          if (card.isArchived ||
              !card.supportsBalanceRefresh ||
              !card.needsRefresh) {
            return false;
          }
          break;
        case CardFilterMode.depleted:
          if (card.isArchived || !card.isDepleted) return false;
          break;
        case CardFilterMode.archived:
          if (!card.isArchived) return false;
          break;
        case CardFilterMode.all:
          break;
      }

      if (q.isEmpty) return true;
      return card.cardNumber.toLowerCase().contains(q) ||
          card.pin.toLowerCase().contains(q) ||
          card.displayType.toLowerCase().contains(q) ||
          (card.customGroup?.toLowerCase().contains(q) ?? false) ||
          (card.notes?.toLowerCase().contains(q) ?? false) ||
          (card.promoCodeValue?.toLowerCase().contains(q) ?? false);
    }).toList();

    filtered.sort(_compareCardsForSortMode);

    return filtered;
  }

  int _compareCardsForSortMode(GiftCard a, GiftCard b) {
    int cmpExpiry(GiftCard x, GiftCard y) {
      if (x.expiresAt != null && y.expiresAt != null) {
        return x.expiresAt!.compareTo(y.expiresAt!);
      }
      if (x.expiresAt != null) return -1;
      if (y.expiresAt != null) return 1;
      return 0;
    }

    switch (_sortMode) {
      case CardSortMode.smart:
        if (a.needsRefresh != b.needsRefresh) {
          return a.needsRefresh ? -1 : 1;
        }
        final expCmp = cmpExpiry(a, b);
        if (expCmp != 0) return expCmp;
        return (b.balanceGrosze ?? -1).compareTo(a.balanceGrosze ?? -1);

      case CardSortMode.balanceAsc:
        final aBal = a.balanceGrosze;
        final bBal = b.balanceGrosze;
        if (aBal != null && bBal != null) {
          if (aBal != bBal) return aBal.compareTo(bBal);
        } else if (aBal != null) {
          return -1;
        } else if (bBal != null) {
          return 1;
        }
        return cmpExpiry(a, b);

      case CardSortMode.balanceDesc:
        final aBal = a.balanceGrosze ?? -1;
        final bBal = b.balanceGrosze ?? -1;
        if (aBal != bBal) return bBal.compareTo(aBal);
        return cmpExpiry(a, b);

      case CardSortMode.expiryAsc:
        final expCmp = cmpExpiry(a, b);
        if (expCmp != 0) return expCmp;
        return (a.balanceGrosze ?? 999999999)
            .compareTo(b.balanceGrosze ?? 999999999);

      case CardSortMode.newestDesc:
        final createdCmp = b.createdAt.compareTo(a.createdAt);
        if (createdCmp != 0) return createdCmp;
        return (b.id ?? 0).compareTo(a.id ?? 0);
    }
  }

  Map<String, List<GiftCard>> get groupedFilteredCards {
    final list = filteredCards;
    if (_groupingMode == CardGroupingMode.none) {
      return {'Wszystkie karty': list};
    }

    final map = <String, List<GiftCard>>{};
    for (final card in list) {
      final key = switch (_groupingMode) {
        CardGroupingMode.profileType => card.displayType,
        CardGroupingMode.customGroup =>
          (card.customGroup != null && card.customGroup!.trim().isNotEmpty)
              ? card.customGroup!.trim()
              : 'Bez grupy',
        CardGroupingMode.expiry => _expiryBucket(card),
        CardGroupingMode.none => 'Wszystkie karty',
      };
      map.putIfAbsent(key, () => []).add(card);
    }
    return map;
  }

  String _expiryBucket(GiftCard card) {
    if (card.expiresAt == null) return 'Brak daty ważności';
    if (card.isExpired) return 'Wygasłe';
    final days = card.expiresAt!.difference(DateTime.now()).inDays;
    if (days <= 14) return 'Wygasają wkrótce (≤ 14 dni)';
    if (days <= 60) return 'Wygasają w ciągu 2 miesięcy';
    return 'Długa ważność (> 60 dni)';
  }

  /// Returns cards ordered for balance refreshing (flagged first, then never checked, then oldest checked).
  /// Single-use discount vouchers are excluded because zabka.pl/karta-zabka only checks gift cards.
  List<GiftCard> buildBalanceRefreshQueue({bool onlyFlaggedOrUnknown = false}) {
    final candidates = _cards.where((c) {
      if (c.isArchived || !c.supportsBalanceRefresh) return false;
      if (onlyFlaggedOrUnknown) {
        return c.needsRefresh || c.balanceGrosze == null;
      }
      return !c.isDepleted || c.needsRefresh;
    }).toList();

    candidates.sort((a, b) {
      if (a.needsRefresh != b.needsRefresh) return a.needsRefresh ? -1 : 1;
      if (a.lastCheckedAt == null && b.lastCheckedAt != null) return -1;
      if (a.lastCheckedAt != null && b.lastCheckedAt == null) return 1;
      if (a.lastCheckedAt != null && b.lastCheckedAt != null) {
        return a.lastCheckedAt!.compareTo(b.lastCheckedAt!);
      }
      return a.createdAt.compareTo(b.createdAt);
    });
    return candidates;
  }

  // -------------------- CARD CRUD --------------------

  Future<GiftCard> addOrUpdateManualCard({
    required String cardNumber,
    required String pin,
    String? productScope,
    String? customGroup,
    String? notes,
    int? balanceGrosze,
    DateTime? expiresAt,
  }) async {
    final now = DateTime.now();
    final saved = await db.upsertGiftCard(
      GiftCard(
        cardNumber: cardNumber.replaceAll(RegExp(r'\D'), ''),
        pin: pin.replaceAll(RegExp(r'\D'), ''),
        productScope:
            (productScope?.trim().isEmpty ?? true) ? null : productScope!.trim(),
        customGroup:
            (customGroup?.trim().isEmpty ?? true) ? null : customGroup!.trim(),
        notes: (notes?.trim().isEmpty ?? true) ? null : notes!.trim(),
        balanceGrosze: balanceGrosze,
        expiresAt: expiresAt,
        needsRefresh: balanceGrosze == null,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await reloadAll();
    _triggerAutoBackup();
    return saved;
  }

  Future<({int added, int updated})> addVouchersBatch({
    required List<String> codes,
    required String promotionName,
    int? valueGrosze,
    DateTime? expiresAt,
    String? customGroup,
    String? notes,
    String? redeemInstruction,
  }) async {
    final now = DateTime.now();
    final scope = promotionName.trim().isEmpty
        ? 'Bon rabatowy Żabka'
        : promotionName.trim();
    final trimmedGroup =
        (customGroup?.trim().isEmpty ?? true) ? null : customGroup!.trim();
    final trimmedNotes = (notes?.trim().isEmpty ?? true) ? null : notes!.trim();
    final instruction = (redeemInstruction?.trim().isEmpty ?? true)
        ? PromoProductCatalog.defaultVoucherRedeemRules
        : redeemInstruction!.trim();

    var added = 0;
    var updated = 0;
    final seen = <String>{};

    for (final raw in codes) {
      final normalized = GiftCard.normalizeIdentifier(raw, CardKind.voucher);
      if (normalized.length < 4 || !seen.add(normalized)) continue;
      final existing = await db.getGiftCardByNumber(normalized);
      await db.upsertGiftCard(
        GiftCard(
          cardKind: CardKind.voucher,
          cardNumber: normalized,
          pin: '',
          productScope: scope,
          customGroup: trimmedGroup,
          notes: trimmedNotes,
          balanceGrosze: valueGrosze,
          balanceIsEstimated: false,
          expiresAt: expiresAt,
          needsRefresh: false,
          redeemInstruction: instruction,
          createdAt: now,
          updatedAt: now,
        ),
      );
      if (existing == null) {
        added++;
      } else {
        updated++;
      }
    }

    if (added > 0 || updated > 0) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return (added: added, updated: updated);
  }

  Future<void> updateCardDetails({
    required int cardId,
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
  }) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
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
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Marks a single-use discount voucher as used (0,00 zł, no zabka.pl refresh needed).
  /// Auto-archives immediately when [settings.autoArchiveDepleted] is enabled.
  Future<void> markVoucherUsed(int cardId) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      balanceGrosze: 0,
      balanceIsEstimated: false,
      needsRefresh: false,
      markedUsedAt: DateTime.now(),
      isArchived: settings.autoArchiveDepleted ? true : null,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Quick checkout action: marks card as just used at register and queues it for balance refresh.
  /// When [estimatedRemainingGrosze] is provided, immediately updates the local balance as estimated
  /// so subsequent calculator runs do not re-suggest already-spent funds.
  Future<void> markCardUsedAtCheckout(
    int cardId, {
    int? estimatedRemainingGrosze,
  }) async {
    final existing = _cards.where((c) => c.id == cardId).firstOrNull;
    if (existing != null && existing.isVoucher) {
      await markVoucherUsed(cardId);
      return;
    }

    final clampedEstimate = estimatedRemainingGrosze != null
        ? (estimatedRemainingGrosze < 0 ? 0 : estimatedRemainingGrosze)
        : null;
    await db.updateGiftCardEditableFields(
      id: cardId,
      balanceGrosze: clampedEstimate,
      balanceIsEstimated: clampedEstimate != null ? true : null,
      needsRefresh: true,
      markedUsedAt: DateTime.now(),
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Restores a card's or voucher's prior balance & flags (e.g. from Checkout Undo SnackBar).
  Future<void> restoreCardCheckoutState({
    required int cardId,
    required int? previousBalanceGrosze,
    required bool previousBalanceIsEstimated,
    required bool previousNeedsRefresh,
    required DateTime? previousMarkedUsedAt,
    bool? previousIsArchived,
  }) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      balanceGrosze: previousBalanceGrosze,
      balanceIsEstimated: previousBalanceIsEstimated,
      needsRefresh: previousNeedsRefresh,
      markedUsedAt: previousMarkedUsedAt,
      clearMarkedUsedAt: previousMarkedUsedAt == null,
      isArchived: previousIsArchived,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> toggleNeedsRefresh(int cardId, bool value) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      needsRefresh: value,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> setCardArchived(int cardId, bool archived) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      isArchived: archived,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<int> setCardsArchivedBatch(
    Iterable<int> cardIds,
    bool archived,
  ) async {
    var count = 0;
    for (final id in cardIds) {
      await db.updateGiftCardEditableFields(
        id: id,
        isArchived: archived,
      );
      count++;
    }
    if (count > 0) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return count;
  }

  Future<int> setCardsGroupBatch(
    Iterable<int> cardIds,
    String? customGroup,
  ) async {
    final trimmed = customGroup?.trim();
    final clear = trimmed == null || trimmed.isEmpty;
    var count = 0;
    for (final id in cardIds) {
      await db.updateGiftCardEditableFields(
        id: id,
        customGroup: clear ? null : trimmed,
        clearCustomGroup: clear,
      );
      count++;
    }
    if (count > 0) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return count;
  }

  /// Archives unarchived depleted (0,00 zł) cards in a single tap.
  /// By default skips cards whose 0,00 zł balance is still only estimated/unverified
  /// so they stay in the balance refresh queue until confirmed.
  Future<int> archiveAllDepletedCards({bool includeEstimated = false}) async {
    final targets = includeEstimated
        ? unarchivedDepletedCards
        : verifiedDepletedCards;
    final ids = targets.map((c) => c.id).whereType<int>().toList();
    return setCardsArchivedBatch(ids, true);
  }

  Future<void> permanentlyDeleteCard(int cardId) async {
    await db.permanentlyDeleteGiftCard(cardId);
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Persists parsed response from zabka.pl/wp-json/voucher-api/v1/data/{card_number}.
  Future<ParsedZabkaBalanceResponse> applyZabkaBalancePayload({
    required String cardNumber,
    required Map<String, dynamic> payload,
  }) async {
    final parsed = ZabkaHtmlParser.parseApiPayload(payload);
    await db.updateCardBalanceResult(
      cardNumber: cardNumber,
      balanceGrosze: parsed.balanceGrosze,
      profileId: parsed.profileId,
      expiresAt: parsed.expiresAt,
      expiresAtRaw: parsed.expiresAtRaw,
      details: parsed.details,
      events: parsed.events,
      autoArchiveIfDepleted: settings.autoArchiveDepleted,
    );
    await reloadAll();
    _triggerAutoBackup();
    return parsed;
  }

  /// Immediately persists a one-time card returned by gameticon.com/api/mondelez/redeem.
  Future<GiftCard> saveGameticonRedeemedCard({
    required int? promoCodeId,
    required String? promoCodeText,
    required Map<String, dynamic> cardJson,
  }) async {
    final now = DateTime.now();
    final serial = (cardJson['serial'] as String? ?? '').trim();
    final pin = (cardJson['pin'] as String? ?? '').trim();
    final validTo = cardJson['validTo'] as String?;
    final redeemInstruction = cardJson['redeemInstruction'] as String?;

    final saved = await db.saveRedeemedCard(
      promoCodeId: promoCodeId,
      promoCodeText: promoCodeText,
      card: GiftCard(
        promoCodeId: promoCodeId,
        promoCodeValue: promoCodeText,
        cardNumber: serial.replaceAll(RegExp(r'\D'), ''),
        pin: pin.replaceAll(RegExp(r'\D'), ''),
        productScope: '7Days',
        expiresAt: ZabkaHtmlParser.parseFlexibleDate(validTo),
        expiresAtRaw: validTo,
        redeemInstruction: redeemInstruction,
        needsRefresh: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await reloadAll();
    // Run backup immediately without delay for one-time Gameticon cards!
    await backupService.runAutoBackup();
    notifyListeners();
    return saved;
  }

  /// Immediately persists a won voucher from Joy "Pepsi Graj o Szamę" and marks
  /// the pull-tab promo code as redeemed.
  Future<GiftCard> savePepsiRedeemedVoucher({
    required int? promoCodeId,
    required String? promoCodeText,
    required String voucherCode,
    int? valueGrosze,
    String? expiresAtRaw,
    DateTime? expiresAt,
    String promotionName = 'Pepsi Graj o Szamę',
  }) async {
    final now = DateTime.now();
    final resolvedExpiry = expiresAt ??
        ZabkaHtmlParser.parseFlexibleDate(expiresAtRaw) ??
        ZabkaHtmlParser.parseFlexibleDate(
          PromoCatalogId.pepsiGrajOSzame.defaultExpiryRaw,
        );

    final saved = await db.saveRedeemedCard(
      promoCodeId: promoCodeId,
      promoCodeText: promoCodeText,
      card: GiftCard(
        cardKind: CardKind.voucher,
        promoCodeId: promoCodeId,
        promoCodeValue: promoCodeText,
        cardNumber: GiftCard.normalizeIdentifier(voucherCode, CardKind.voucher),
        pin: '',
        productScope: promotionName,
        balanceGrosze:
            valueGrosze ?? PromoCatalogId.pepsiGrajOSzame.defaultNominalGrosze,
        balanceIsEstimated: false,
        expiresAt: resolvedExpiry,
        expiresAtRaw:
            expiresAtRaw ?? PromoCatalogId.pepsiGrajOSzame.defaultExpiryRaw,
        redeemInstruction: PromoProductCatalog.defaultVoucherRedeemRules,
        needsRefresh: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await reloadAll();
    // Run backup immediately so a won voucher code is never lost.
    await backupService.runAutoBackup();
    notifyListeners();
    return saved;
  }

  Future<void> markPromoCodeWonPendingEmail({
    required int promoCodeId,
    String? message,
  }) async {
    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: PromoCodeStatus.redeemed,
      redeemedAt: DateTime.now(),
      lastError: message ?? 'Wygrana — wklej bon z e-maila.',
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> recordPromoCodeNoWin({
    required int promoCodeId,
    String? message,
  }) async {
    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: PromoCodeStatus.noWin,
      redeemedAt: DateTime.now(),
      lastError: message ?? 'Brak wygranej.',
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Counts how many "Pepsi Graj o Szamę" pull-tab codes were submitted today
  /// (both won and no-win count toward the official 10 submissions/day limit, pkt 14).
  int pepsiSubmissionsToday({DateTime? now}) {
    final ref = now ?? DateTime.now();
    return _promoCodes.where((code) {
      if (code.campaign != PromoCampaign.pepsiGrajOSzame) return false;
      if (code.status != PromoCodeStatus.redeemed &&
          code.status != PromoCodeStatus.noWin) {
        return false;
      }
      final ts = code.redeemedAt;
      if (ts == null) return false;
      return ts.year == ref.year && ts.month == ref.month && ts.day == ref.day;
    }).length;
  }

  int pepsiRemainingToday({DateTime? now}) =>
      (pepsiDailyLimit - pepsiSubmissionsToday(now: now))
          .clamp(0, pepsiDailyLimit);

  bool isPepsiDailyLimitReached({DateTime? now}) =>
      pepsiSubmissionsToday(now: now) >= pepsiDailyLimit;

  /// Checks the public Joy by PepsiCo API (`participation-status/3041`) to verify
  /// whether "Pepsi Graj o Szamę" is currently accepting entries.
  Future<PepsiParticipationStatus> checkPepsiParticipationStatus() async {
    if (_isCheckingPepsiStatus && _pepsiParticipationStatus != null) {
      return _pepsiParticipationStatus!;
    }
    _isCheckingPepsiStatus = true;
    _safeNotify();
    try {
      final status = await _pepsiPromoApi.fetchParticipationStatus();
      _pepsiParticipationStatus = status;
      return status;
    } finally {
      _isCheckingPepsiStatus = false;
      _safeNotify();
    }
  }

  /// Records a promo code failure. When [markCampaignFailed] is true and the code has
  /// failed across all active redeem campaigns, it is automatically marked `exhausted`
  /// and permanently removed from all queues and move suggestions.
  /// Returns `true` if the code became exhausted.
  Future<bool> recordPromoCodeFailure({
    required int promoCodeId,
    required PromoCampaign campaign,
    required PromoCodeStatus status,
    required String message,
    required bool markCampaignFailed,
  }) async {
    final existing = _promoCodes.where((p) => p.id == promoCodeId).firstOrNull;
    final supportsCrossExhaustion = campaign.supportsCrossCampaignMove;
    final nextFailed = <PromoCampaign>{
      ...?existing?.failedCampaigns,
      if (markCampaignFailed && supportsCrossExhaustion) campaign,
    };

    final exhausted = supportsCrossExhaustion &&
        PromoCampaign.activeRedeemCampaigns.every(nextFailed.contains);

    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: exhausted ? PromoCodeStatus.exhausted : status,
      lastError: exhausted
          ? 'Kod nie działa w żadnej promocji.'
          : message,
      failedCampaigns: nextFailed,
    );
    await reloadAll();
    _triggerAutoBackup();
    return exhausted;
  }

  Future<void> markPromoCodeExhausted(int promoCodeId) async {
    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: PromoCodeStatus.exhausted,
      lastError: 'Odrzucony ręcznie.',
      failedCampaigns: PromoCampaign.activeRedeemCampaigns,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<int> deleteAllExhaustedPromoCodes() async {
    final removed = await db.deleteExhaustedPromoCodes();
    if (removed > 0) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return removed;
  }

  // -------------------- PROMO CODES & BULK IMPORT --------------------

  /// Parses raw pasted promo codes separated by newlines, spaces, tabs, commas,
  /// or semicolons, returning deduplicated non-empty codes in original order.
  static List<String> parsePromoCodes(String rawText) {
    final seen = <String>{};
    final result = <String>[];
    for (final token in rawText.split(RegExp(r'[\s,;]+'))) {
      final cleaned = token.trim();
      if (cleaned.isNotEmpty && seen.add(cleaned)) {
        result.add(cleaned);
      }
    }
    return result;
  }

  Future<BatchPromoImportResult> addPromoCodesBulk({
    required PromoCampaign campaign,
    required String rawText,
    String? customAccessPin,
  }) async {
    final lines = parsePromoCodes(rawText);
    if (lines.isEmpty) {
      return const BatchPromoImportResult(
        added: 0,
        reassigned: 0,
        skipped: 0,
      );
    }

    final pinToStore =
        (customAccessPin != null && customAccessPin.trim().isNotEmpty)
            ? customAccessPin.trim()
            : null;

    final result = await db.insertPromoCodesBatch(
      campaign: campaign,
      codes: lines,
      accessPin: pinToStore,
    );
    if (result.totalAffected > 0) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return result;
  }

  Future<void> movePromoCodeToCampaign(
    int promoCodeId,
    PromoCampaign newCampaign,
  ) async {
    await db.changePromoCodeCampaign(id: promoCodeId, newCampaign: newCampaign);
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<int> moveInvalidCodesToCampaign({
    required PromoCampaign fromCampaign,
    required PromoCampaign toCampaign,
  }) async {
    final targets = movableInvalidCodes(
      fromCampaign: fromCampaign,
      toCampaign: toCampaign,
    );
    for (final item in targets) {
      await db.changePromoCodeCampaign(id: item.id!, newCampaign: toCampaign);
    }
    if (targets.isNotEmpty) {
      await reloadAll();
      _triggerAutoBackup();
    }
    return targets.length;
  }

  Future<void> updatePromoCodePin(int promoCodeId, String newPin) async {
    await db.updatePromoCodeAccessPin(promoCodeId, newPin.trim());
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> resetPromoCodeToPending(int promoCodeId) async {
    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: PromoCodeStatus.pending,
      lastError: null,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> deletePromoCode(int promoCodeId) async {
    await db.deletePromoCode(promoCodeId);
    await reloadAll();
    _triggerAutoBackup();
  }

  // -------------------- GAMINGCARDS AUTO QUEUE --------------------

  Future<void> runGamingcardsQueue({List<PromoCode>? specificCodes}) async {
    if (_gamingQueue.isRunning) return;

    final queue = specificCodes ?? pendingCodesFor(PromoCampaign.gamingZabka);
    if (queue.isEmpty) return;

    _cancelGamingQueue = false;
    final logs = <String>[];
    var succeeded = 0;
    var failed = 0;

    _gamingQueue = GamingcardsQueueState(
      isRunning: true,
      processed: 0,
      total: queue.length,
      succeeded: 0,
      failed: 0,
      statusMessage: 'Start kolejki (${queue.length} kodów)...',
      logs: logs,
    );
    notifyListeners();

    final delayMs = settings.gamingRequestDelayMs;

    for (var i = 0; i < queue.length; i++) {
      if (_cancelGamingQueue) {
        logs.add('Zatrzymano kolejkę przez użytkownika.');
        break;
      }

      final item = queue[i];
      final effectivePin = (item.accessPin != null && item.accessPin!.isNotEmpty)
          ? item.accessPin!
          : settings.defaultAccessPin;

      _gamingQueue = _gamingQueue.copyWith(
        currentCode: item.code,
        statusMessage: 'Przetwarzam ${i + 1}/${queue.length}: ${item.code}',
        logs: List.unmodifiable(logs),
      );
      notifyListeners();

      final outcome = await _gamingcardsApi.redeemCode(
        rawCode: item.code,
        accessPin: effectivePin,
        fallbackDefaultPin: settings.defaultAccessPin,
        promoCodeId: item.id,
        onPersistAccessPin: (pin) async {
          if (item.id != null) {
            await db.updatePromoCodeAccessPin(item.id!, pin);
          }
        },
      );

      if (outcome.isSuccess && outcome.card != null) {
        await db.saveRedeemedCard(
          promoCodeId: item.id,
          promoCodeText: item.code,
          card: outcome.card!,
        );
        succeeded++;
        logs.add('OK ${item.code} → karta ${outcome.card!.formattedCardNumber}');
        await reloadAll();
        await backupService.runAutoBackup();
      } else {
        failed++;
        final newStatus = switch (outcome.kind) {
          GamingcardsOutcomeKind.invalidCode => PromoCodeStatus.invalid,
          GamingcardsOutcomeKind.alreadyTaken => PromoCodeStatus.taken,
          _ => PromoCodeStatus.error,
        };
        final isPermanentRejection =
            outcome.kind == GamingcardsOutcomeKind.invalidCode;
        var becameExhausted = false;
        if (item.id != null) {
          becameExhausted = await recordPromoCodeFailure(
            promoCodeId: item.id!,
            campaign: PromoCampaign.gamingZabka,
            status: newStatus,
            message: outcome.message ?? 'Błąd aktywacji kodu.',
            markCampaignFailed: isPermanentRejection,
          );
        }
        logs.add(
          becameExhausted
              ? 'ODRZUCONO ${item.code}: nie działa w żadnej promocji.'
              : 'BŁĄD ${item.code}: ${outcome.message}',
        );

        if (outcome.kind == GamingcardsOutcomeKind.lockedRateLimit) {
          _gamingQueue = _gamingQueue.copyWith(
            isRunning: false,
            processed: i + 1,
            succeeded: succeeded,
            failed: failed,
            clearCurrentCode: true,
            lockedOut: true,
            statusMessage:
                'Zatrzymano: blokada 15 min po stronie gaming.zabka.pl.',
            logs: List.unmodifiable(logs),
          );
          notifyListeners();
          _triggerAutoBackup();
          return;
        }
      }

      _gamingQueue = _gamingQueue.copyWith(
        processed: i + 1,
        succeeded: succeeded,
        failed: failed,
        logs: List.unmodifiable(logs),
      );
      notifyListeners();

      // Throttle between requests (1.5-3s default) to stay safely below rate limits.
      if (i < queue.length - 1 && !_cancelGamingQueue) {
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
    }

    _gamingQueue = _gamingQueue.copyWith(
      isRunning: false,
      clearCurrentCode: true,
      statusMessage:
          'Zakończono: $succeeded odebranych, $failed błędów z ${queue.length}.',
      logs: List.unmodifiable(logs),
    );
    notifyListeners();
    _triggerAutoBackup();
  }

  void stopGamingcardsQueue() {
    _cancelGamingQueue = true;
    notifyListeners();
  }

  // -------------------- GROUPS --------------------

  Future<void> addOrUpdateGroup(String name, int colorValue) async {
    if (name.trim().isEmpty) return;
    await db.upsertGroup(name, colorValue);
    await reloadAll();
    _triggerAutoBackup();
  }

  Future<void> deleteGroup(String name) async {
    await db.deleteGroup(name);
    await reloadAll();
    _triggerAutoBackup();
  }

  // -------------------- SETTINGS & BACKUP --------------------

  Future<void> setDefaultAccessPin(String pin) async {
    await settings.setDefaultAccessPin(pin);
    notifyListeners();
  }

  Future<void> setCheckoutMaxBrightness(bool enabled) async {
    await settings.setCheckoutMaxBrightness(enabled);
    notifyListeners();
  }

  Future<void> setAutoArchiveDepleted(bool enabled) async {
    await settings.setAutoArchiveDepleted(enabled);
    notifyListeners();
  }

  int get plannerTransactionCount => settings.plannerTransactionCount;

  Future<void> setPlannerTransactionCount(int count) async {
    await settings.setPlannerTransactionCount(count);
    notifyListeners();
  }

  Future<void> setGamingRequestDelayMs(int ms) async {
    await settings.setGamingRequestDelayMs(ms);
    notifyListeners();
  }

  ThemeMode get themeMode => settings.themeMode;

  Future<void> setThemeMode(ThemeMode mode) async {
    await settings.setThemeMode(mode);
    notifyListeners();
  }

  Future<PickedSafFolder?> pickAndConfigureAutoBackupFolder() async {
    final picked = await NativeBridge.pickBackupFolder();
    if (picked == null) return null;
    await settings.setAutoBackupFolder(uri: picked.uri, name: picked.name);
    await backupService.runAutoBackup();
    notifyListeners();
    return picked;
  }

  Future<void> clearAutoBackupFolder() async {
    await settings.setAutoBackupFolder(uri: null, name: null);
    notifyListeners();
  }

  Future<BackupResult> runBackupNow() async {
    final res = await backupService.runAutoBackup();
    notifyListeners();
    return res;
  }

  Future<MergeImportStats?> importBackupFromFile() async {
    final stats = await backupService.pickAndImportJson();
    if (stats != null) {
      await reloadAll();
    }
    return stats;
  }

  void _triggerAutoBackup() {
    _pendingBackup = (_pendingBackup ?? Future<void>.value()).then((_) async {
      if (_disposed) return;
      await backupService.runAutoBackup();
      _safeNotify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _gamingcardsApi.close();
    super.dispose();
  }
}
