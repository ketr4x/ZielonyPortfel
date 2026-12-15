import '../models/card_group.dart';
import '../models/gift_card.dart';
import '../models/promo_code.dart';

class BatchPromoImportResult {
  const BatchPromoImportResult({
    required this.added,
    required this.reassigned,
    required this.skipped,
  });

  final int added;
  final int reassigned;
  final int skipped;

  int get totalAffected => added + reassigned;
}

class MergeImportStats {
  const MergeImportStats({
    required this.cardsAdded,
    required this.cardsUpdated,
    required this.promoCodesAdded,
    required this.promoCodesUpdated,
    required this.groupsAdded,
  });

  final int cardsAdded;
  final int cardsUpdated;
  final int promoCodesAdded;
  final int promoCodesUpdated;
  final int groupsAdded;
}

abstract class WalletRepository {
  Future<List<PromoCode>> getAllPromoCodes();
  Future<PromoCode?> getPromoCodeByCode(String code);
  Future<BatchPromoImportResult> insertPromoCodesBatch({
    required PromoCampaign campaign,
    required List<String> codes,
    String? accessPin,
  });
  Future<void> changePromoCodeCampaign({
    required int id,
    required PromoCampaign newCampaign,
  });
  Future<PromoCode> upsertPromoCode(PromoCode promoCode);
  Future<void> updatePromoCodeAccessPin(int id, String accessPin);
  Future<void> updatePromoCodeStatus({
    required int id,
    required PromoCodeStatus status,
    String? lastError,
    DateTime? redeemedAt,
    Set<PromoCampaign>? failedCampaigns,
  });
  Future<int> deleteExhaustedPromoCodes();
  Future<void> deletePromoCode(int id);

  Future<List<GiftCard>> getAllGiftCards();
  Future<GiftCard?> getGiftCardByNumber(String cardNumber);
  Future<GiftCard> upsertGiftCard(GiftCard card);
  Future<GiftCard> saveRedeemedCard({
    int? promoCodeId,
    String? promoCodeText,
    required GiftCard card,
  });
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
  });
  Future<void> updateCardBalanceResult({
    required String cardNumber,
    required int? balanceGrosze,
    required String? profileId,
    required DateTime? expiresAt,
    required String? expiresAtRaw,
    required List<CardDetailEntry> details,
    required List<CardOperationEvent> events,
    bool autoArchiveIfDepleted = false,
  });
  Future<void> permanentlyDeleteGiftCard(int id);

  Future<List<CardGroup>> getAllGroups();
  Future<CardGroup> upsertGroup(String name, int colorValue);
  Future<void> deleteGroup(String name);

  Future<MergeImportStats> mergeBackupData({
    required List<CardGroup> groups,
    required List<PromoCode> promoCodes,
    required List<GiftCard> cards,
  });

  Future<void> close();
}
