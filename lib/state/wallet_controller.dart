import 'dart:async';

import 'package:flutter/material.dart';

import '../data/wallet_repository.dart';
import '../models/card_group.dart';
import '../models/gift_card.dart';
import '../models/promo_code.dart';
import '../services/backup_service.dart';
import '../services/gamingcards_api.dart';
import '../services/native_bridge.dart';
import '../services/settings_service.dart';
import '../services/zabka_html_parser.dart';

enum CardFilterMode {
  active('Aktywne'),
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
  }) : _gamingcardsApi = gamingcardsApi ?? GamingcardsApiClient();

  final WalletRepository db;
  final SettingsService settings;
  final BackupService backupService;
  final GamingcardsApiClient _gamingcardsApi;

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

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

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

  List<GiftCard> get cardsNeedingRefresh =>
      _cards.where((c) => !c.isArchived && c.needsRefresh).toList();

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

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  List<GiftCard> get filteredCards {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _cards.where((card) {
      switch (_filterMode) {
        case CardFilterMode.active:
          if (card.isArchived || card.isDepleted) return false;
          break;
        case CardFilterMode.needsRefresh:
          if (card.isArchived || !card.needsRefresh) return false;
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

    filtered.sort((a, b) {
      // Prioritize cards flagged as needing refresh, then expiring soonest, then highest balance.
      if (a.needsRefresh != b.needsRefresh) {
        return a.needsRefresh ? -1 : 1;
      }
      if (a.expiresAt != null && b.expiresAt != null) {
        final cmp = a.expiresAt!.compareTo(b.expiresAt!);
        if (cmp != 0) return cmp;
      } else if (a.expiresAt != null) {
        return -1;
      } else if (b.expiresAt != null) {
        return 1;
      }
      return (b.balanceGrosze ?? -1).compareTo(a.balanceGrosze ?? -1);
    });

    return filtered;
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
  List<GiftCard> buildBalanceRefreshQueue({bool onlyFlaggedOrUnknown = false}) {
    final candidates = _cards.where((c) {
      if (c.isArchived) return false;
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

  Future<void> updateCardDetails({
    required int cardId,
    String? pin,
    String? productScope,
    String? customGroup,
    bool clearCustomGroup = false,
    String? notes,
    bool clearNotes = false,
  }) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      pin: pin,
      productScope: productScope,
      customGroup: customGroup,
      clearCustomGroup: clearCustomGroup,
      notes: notes,
      clearNotes: clearNotes,
    );
    await reloadAll();
    _triggerAutoBackup();
  }

  /// Quick checkout action: marks card as just used at register and queues it for balance refresh.
  Future<void> markCardUsedAtCheckout(int cardId) async {
    await db.updateGiftCardEditableFields(
      id: cardId,
      needsRefresh: true,
      markedUsedAt: DateTime.now(),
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
    final nextFailed = <PromoCampaign>{
      ...?existing?.failedCampaigns,
      if (markCampaignFailed &&
          PromoCampaign.activeRedeemCampaigns.contains(campaign))
        campaign,
    };

    final exhausted =
        PromoCampaign.activeRedeemCampaigns.every(nextFailed.contains);

    await db.updatePromoCodeStatus(
      id: promoCodeId,
      status: exhausted ? PromoCodeStatus.exhausted : status,
      lastError: exhausted
          ? 'Kod nie zadziałał w żadnej promocji (Gamingcards i 7Days) — wykluczony z kolejek.'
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
      lastError: 'Odrzucony ręcznie — wykluczony ze wszystkich kolejek.',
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

  Future<BatchPromoImportResult> addPromoCodesBulk({
    required PromoCampaign campaign,
    required String rawText,
    String? customAccessPin,
  }) async {
    final lines = rawText
        .split(RegExp(r'[\r\n,;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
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
