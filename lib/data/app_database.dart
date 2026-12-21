import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/card_group.dart';
import '../models/gift_card.dart';
import '../models/promo_code.dart';
import 'wallet_repository.dart';

export 'wallet_repository.dart'
    show BatchPromoImportResult, MergeImportStats, WalletRepository;

class AppDatabase implements WalletRepository {
  AppDatabase({Database? testDatabase}) : _db = testDatabase;

  static const _dbName = 'zielony_portfel.db';
  static const _dbVersion = 4;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, _dbName);
    _db = await openDatabase(
      dbPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // WAL mode provides atomic, crash-safe persistence so coupons aren't lost.
        await db.rawQuery('PRAGMA journal_mode = WAL');
      },
      onCreate: (db, version) async {
        await createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE promo_codes ADD COLUMN failed_campaigns TEXT NOT NULL DEFAULT ''",
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            'ALTER TABLE gift_cards ADD COLUMN balance_is_estimated INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            "ALTER TABLE gift_cards ADD COLUMN card_kind TEXT NOT NULL DEFAULT 'gift_card'",
          );
        }
      },
    );
    return _db!;
  }

  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE promo_codes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        campaign TEXT NOT NULL,
        code TEXT NOT NULL UNIQUE,
        access_pin TEXT,
        status TEXT NOT NULL DEFAULT 'pending',
        failed_campaigns TEXT NOT NULL DEFAULT '',
        redeemed_at TEXT,
        last_error TEXT,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE gift_cards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        card_kind TEXT NOT NULL DEFAULT 'gift_card',
        promo_code_id INTEGER,
        promo_code_value TEXT,
        card_number TEXT NOT NULL UNIQUE,
        pin TEXT NOT NULL,
        profile_id TEXT,
        product_scope TEXT,
        custom_group TEXT,
        notes TEXT,
        balance_grosze INTEGER,
        balance_is_estimated INTEGER NOT NULL DEFAULT 0,
        expires_at TEXT,
        expires_at_raw TEXT,
        last_checked_at TEXT,
        needs_refresh INTEGER NOT NULL DEFAULT 0,
        marked_used_at TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0,
        details_json TEXT NOT NULL DEFAULT '[]',
        events_json TEXT NOT NULL DEFAULT '[]',
        wallet_share_url TEXT,
        wallet_apple_url TEXT,
        wallet_google_url TEXT,
        redeem_instruction TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (promo_code_id) REFERENCES promo_codes (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE card_groups (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        color_value INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_promo_codes_campaign_status ON promo_codes (campaign, status)',
    );
    await db.execute(
      'CREATE INDEX idx_gift_cards_archived_refresh ON gift_cards (is_archived, needs_refresh)',
    );
  }

  @override
  Future<void> close() async {
    final db = _db;
    if (db != null) {
      await db.close();
      _db = null;
    }
  }

  // -------------------- PROMO CODES --------------------

  @override
  Future<List<PromoCode>> getAllPromoCodes() async {
    final db = await database;
    final rows = await db.query(
      'promo_codes',
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(PromoCode.fromDbMap).toList();
  }

  @override
  Future<PromoCode?> getPromoCodeByCode(String code) async {
    final db = await database;
    final rows = await db.query(
      'promo_codes',
      where: 'code = ?',
      whereArgs: [code.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PromoCode.fromDbMap(rows.first);
  }

  /// Inserts multiple promo codes.
  /// If a code already exists under a DIFFERENT campaign and is NOT redeemed
  /// (e.g. mistakenly added to Gamingcards instead of 7Days), reassigns it to
  /// [campaign] and resets status to `pending` so it can be redeemed cleanly.
  @override
  Future<BatchPromoImportResult> insertPromoCodesBatch({
    required PromoCampaign campaign,
    required List<String> codes,
    String? accessPin,
  }) async {
    final db = await database;
    final now = DateTime.now();
    var added = 0;
    var reassigned = 0;
    var skipped = 0;

    await db.transaction((txn) async {
      final seen = <String>{};
      for (final raw in codes) {
        final cleaned = raw.trim();
        if (cleaned.isEmpty || !seen.add(cleaned)) continue;

        final existing = await txn.query(
          'promo_codes',
          where: 'code = ?',
          whereArgs: [cleaned],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final current = PromoCode.fromDbMap(existing.first);
          // Reassign only if not redeemed, not exhausted, and hasn't already failed on the target campaign.
          if (current.canMoveTo(campaign)) {
            await txn.update(
              'promo_codes',
              {
                'campaign': campaign.dbValue,
                'status': PromoCodeStatus.pending.dbValue,
                'last_error': null,
                if (accessPin != null && accessPin.isNotEmpty)
                  'access_pin': accessPin,
                'updated_at': now.toIso8601String(),
              },
              where: 'id = ?',
              whereArgs: [current.id],
            );
            reassigned++;
          } else {
            skipped++;
          }
          continue;
        }

        final item = PromoCode(
          campaign: campaign,
          code: cleaned,
          accessPin: accessPin,
          status: PromoCodeStatus.pending,
          createdAt: now,
          updatedAt: now,
        );
        await txn.insert('promo_codes', item.toDbMap());
        added++;
      }
    });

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
    final db = await database;
    await db.update(
      'promo_codes',
      {
        'campaign': newCampaign.dbValue,
        'status': PromoCodeStatus.pending.dbValue,
        'last_error': null,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<PromoCode> upsertPromoCode(PromoCode promoCode) async {
    final db = await database;
    final now = DateTime.now();
    final existing = await getPromoCodeByCode(promoCode.code);

    if (existing == null) {
      final toInsert = promoCode.copyWith(updatedAt: now);
      final id = await db.insert('promo_codes', toInsert.toDbMap());
      return toInsert.copyWith(id: id);
    }

    final merged = existing.copyWith(
      campaign: promoCode.campaign,
      accessPin: promoCode.accessPin ?? existing.accessPin,
      status: promoCode.status,
      redeemedAt: promoCode.redeemedAt ?? existing.redeemedAt,
      lastError: promoCode.lastError,
      clearLastError: promoCode.lastError == null,
      notes: promoCode.notes ?? existing.notes,
      updatedAt: now,
    );
    await db.update(
      'promo_codes',
      merged.toDbMap(),
      where: 'id = ?',
      whereArgs: [existing.id],
    );
    return merged;
  }

  @override
  Future<void> updatePromoCodeAccessPin(int id, String accessPin) async {
    final db = await database;
    await db.update(
      'promo_codes',
      {
        'access_pin': accessPin,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> updatePromoCodeStatus({
    required int id,
    required PromoCodeStatus status,
    String? lastError,
    DateTime? redeemedAt,
    Set<PromoCampaign>? failedCampaigns,
  }) async {
    final db = await database;
    await db.update(
      'promo_codes',
      {
        'status': status.dbValue,
        'last_error': lastError,
        if (failedCampaigns != null)
          'failed_campaigns': PromoCode.encodeFailedCampaigns(failedCampaigns),
        if (redeemedAt != null) 'redeemed_at': redeemedAt.toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<int> deleteExhaustedPromoCodes() async {
    final db = await database;
    return db.delete(
      'promo_codes',
      where: 'status = ?',
      whereArgs: [PromoCodeStatus.exhausted.dbValue],
    );
  }

  @override
  Future<void> deletePromoCode(int id) async {
    final db = await database;
    await db.delete('promo_codes', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------- GIFT CARDS --------------------

  @override
  Future<List<GiftCard>> getAllGiftCards() async {
    final db = await database;
    final rows = await db.query(
      'gift_cards',
      orderBy: 'is_archived ASC, created_at DESC, id DESC',
    );
    return rows.map(GiftCard.fromDbMap).toList();
  }

  @override
  Future<GiftCard?> getGiftCardByNumber(String cardNumber) async {
    final db = await database;
    final hasLetters = RegExp(r'[A-Za-z]').hasMatch(cardNumber);
    final normalized = GiftCard.normalizeIdentifier(
      cardNumber,
      hasLetters ? CardKind.voucher : CardKind.giftCard,
    );
    final rows = await db.query(
      'gift_cards',
      where: 'card_number = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return GiftCard.fromDbMap(rows.first);
  }

  /// Non-destructive upsert: never clears existing metadata/balance with null values.
  @override
  Future<GiftCard> upsertGiftCard(GiftCard card) async {
    final db = await database;
    return db.transaction((txn) => _upsertGiftCardInTxn(txn, card));
  }

  /// Atomically marks a promo code redeemed and saves the newly obtained gift card.
  /// Guarantees we never lose a one-time card response (e.g., from Gameticon).
  @override
  Future<GiftCard> saveRedeemedCard({
    int? promoCodeId,
    String? promoCodeText,
    required GiftCard card,
  }) async {
    final db = await database;
    final now = DateTime.now();

    return db.transaction((txn) async {
      int? resolvedPromoId = promoCodeId;
      if (resolvedPromoId == null &&
          promoCodeText != null &&
          promoCodeText.trim().isNotEmpty) {
        final rows = await txn.query(
          'promo_codes',
          columns: ['id'],
          where: 'code = ?',
          whereArgs: [promoCodeText.trim()],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          resolvedPromoId = rows.first['id'] as int?;
        }
      }

      if (resolvedPromoId != null) {
        await txn.update(
          'promo_codes',
          {
            'status': PromoCodeStatus.redeemed.dbValue,
            'redeemed_at': now.toIso8601String(),
            'last_error': null,
            'updated_at': now.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [resolvedPromoId],
        );
      }

      return _upsertGiftCardInTxn(
        txn,
        card.copyWith(
          promoCodeId: resolvedPromoId,
          promoCodeValue: promoCodeText ?? card.promoCodeValue,
        ),
      );
    });
  }

  Future<GiftCard> _upsertGiftCardInTxn(
    Transaction txn,
    GiftCard incoming,
  ) async {
    final now = DateTime.now();
    final normalizedNumber = GiftCard.normalizeIdentifier(
      incoming.cardNumber,
      incoming.cardKind,
    );
    final normalizedPin = GiftCard.normalizePin(
      incoming.pin,
      incoming.cardKind,
    );

    final existingRows = await txn.query(
      'gift_cards',
      where: 'card_number = ?',
      whereArgs: [normalizedNumber],
      limit: 1,
    );

    if (existingRows.isEmpty) {
      final toInsert = incoming.copyWith(
        cardNumber: normalizedNumber,
        pin: normalizedPin,
        needsRefresh: incoming.isVoucher ? false : incoming.needsRefresh,
        updatedAt: now,
      );
      final id = await txn.insert('gift_cards', toInsert.toDbMap());
      return toInsert.copyWith(id: id);
    }

    final existing = GiftCard.fromDbMap(existingRows.first);
    final resolvedKind =
        existing.isVoucher || incoming.isVoucher ? CardKind.voucher : CardKind.giftCard;
    final merged = existing.copyWith(
      cardKind: resolvedKind,
      promoCodeId: incoming.promoCodeId ?? existing.promoCodeId,
      promoCodeValue: incoming.promoCodeValue ?? existing.promoCodeValue,
      pin: resolvedKind == CardKind.voucher
          ? ''
          : (normalizedPin.isNotEmpty ? normalizedPin : existing.pin),
      profileId: incoming.profileId ?? existing.profileId,
      productScope: incoming.productScope ?? existing.productScope,
      customGroup: incoming.customGroup ?? existing.customGroup,
      notes: incoming.notes ?? existing.notes,
      balanceGrosze: incoming.balanceGrosze ?? existing.balanceGrosze,
      balanceIsEstimated: incoming.balanceGrosze != null
          ? incoming.balanceIsEstimated
          : existing.balanceIsEstimated,
      expiresAt: incoming.expiresAt ?? existing.expiresAt,
      expiresAtRaw: incoming.expiresAtRaw ?? existing.expiresAtRaw,
      lastCheckedAt: incoming.lastCheckedAt ?? existing.lastCheckedAt,
      needsRefresh: resolvedKind == CardKind.voucher ? false : incoming.needsRefresh,
      markedUsedAt: incoming.markedUsedAt ?? existing.markedUsedAt,
      isArchived: incoming.isArchived,
      details: incoming.details.isNotEmpty ? incoming.details : existing.details,
      events: incoming.events.isNotEmpty ? incoming.events : existing.events,
      walletShareUrl: incoming.walletShareUrl ?? existing.walletShareUrl,
      walletAppleUrl: incoming.walletAppleUrl ?? existing.walletAppleUrl,
      walletGoogleUrl: incoming.walletGoogleUrl ?? existing.walletGoogleUrl,
      redeemInstruction:
          incoming.redeemInstruction ?? existing.redeemInstruction,
      updatedAt: now,
    );

    await txn.update(
      'gift_cards',
      merged.toDbMap(),
      where: 'id = ?',
      whereArgs: [existing.id],
    );
    return merged;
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
    final db = await database;
    final values = <String, Object?>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (pin != null) values['pin'] = pin.replaceAll(RegExp(r'\D'), '');
    if (productScope != null) values['product_scope'] = productScope;
    if (clearCustomGroup) {
      values['custom_group'] = null;
    } else if (customGroup != null) {
      values['custom_group'] = customGroup;
    }
    if (clearNotes) {
      values['notes'] = null;
    } else if (notes != null) {
      values['notes'] = notes;
    }
    if (balanceGrosze != null) values['balance_grosze'] = balanceGrosze;
    if (balanceIsEstimated != null) {
      values['balance_is_estimated'] = balanceIsEstimated ? 1 : 0;
    }
    if (clearExpiresAt) {
      values['expires_at'] = null;
    } else if (expiresAt != null) {
      values['expires_at'] = expiresAt.toIso8601String();
    }
    if (clearExpiresAtRaw) {
      values['expires_at_raw'] = null;
    } else if (expiresAtRaw != null) {
      values['expires_at_raw'] = expiresAtRaw;
    }
    if (clearRedeemInstruction) {
      values['redeem_instruction'] = null;
    } else if (redeemInstruction != null) {
      values['redeem_instruction'] = redeemInstruction;
    }
    if (needsRefresh != null) values['needs_refresh'] = needsRefresh ? 1 : 0;
    if (clearMarkedUsedAt) {
      values['marked_used_at'] = null;
    } else if (markedUsedAt != null) {
      values['marked_used_at'] = markedUsedAt.toIso8601String();
    }
    if (isArchived != null) values['is_archived'] = isArchived ? 1 : 0;

    await db.update('gift_cards', values, where: 'id = ?', whereArgs: [id]);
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
    final db = await database;
    final normalized = cardNumber.replaceAll(RegExp(r'\D'), '');
    final now = DateTime.now();

    final existing = await getGiftCardByNumber(normalized);
    if (existing == null) return;

    final nextBalance = balanceGrosze ?? existing.balanceGrosze;
    final shouldAutoArchive =
        autoArchiveIfDepleted && balanceGrosze != null && balanceGrosze <= 0;

    final updated = existing.copyWith(
      balanceGrosze: nextBalance,
      balanceIsEstimated: false,
      profileId: (profileId != null && profileId.isNotEmpty)
          ? profileId
          : existing.profileId,
      expiresAt: expiresAt ?? existing.expiresAt,
      expiresAtRaw: expiresAtRaw ?? existing.expiresAtRaw,
      lastCheckedAt: now,
      needsRefresh: false,
      isArchived: shouldAutoArchive ? true : existing.isArchived,
      details: details.isNotEmpty ? details : existing.details,
      events: events.isNotEmpty ? events : existing.events,
      updatedAt: now,
    );

    await db.update(
      'gift_cards',
      updated.toDbMap(),
      where: 'id = ?',
      whereArgs: [existing.id],
    );
  }

  @override
  Future<void> permanentlyDeleteGiftCard(int id) async {
    final db = await database;
    await db.delete('gift_cards', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------- CARD GROUPS --------------------

  @override
  Future<List<CardGroup>> getAllGroups() async {
    final db = await database;
    final rows = await db.query('card_groups', orderBy: 'name ASC');
    return rows.map(CardGroup.fromDbMap).toList();
  }

  @override
  Future<CardGroup> upsertGroup(String name, int colorValue) async {
    final db = await database;
    final cleaned = name.trim();
    final existing = await db.query(
      'card_groups',
      where: 'name = ?',
      whereArgs: [cleaned],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final group = CardGroup.fromDbMap(existing.first);
      await db.update(
        'card_groups',
        {'color_value': colorValue},
        where: 'id = ?',
        whereArgs: [group.id],
      );
      return CardGroup(
        id: group.id,
        name: group.name,
        colorValue: colorValue,
        createdAt: group.createdAt,
      );
    }
    final now = DateTime.now();
    final id = await db.insert('card_groups', {
      'name': cleaned,
      'color_value': colorValue,
      'created_at': now.toIso8601String(),
    });
    return CardGroup(
      id: id,
      name: cleaned,
      colorValue: colorValue,
      createdAt: now,
    );
  }

  @override
  Future<void> deleteGroup(String name) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        'gift_cards',
        {
          'custom_group': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'custom_group = ?',
        whereArgs: [name],
      );
      await txn.delete('card_groups', where: 'name = ?', whereArgs: [name]);
    });
  }

  // -------------------- BACKUP MERGE --------------------

  @override
  Future<MergeImportStats> mergeBackupData({
    required List<CardGroup> groups,
    required List<PromoCode> promoCodes,
    required List<GiftCard> cards,
  }) async {
    final db = await database;
    var groupsAdded = 0;
    var promoCodesAdded = 0;
    var promoCodesUpdated = 0;
    var cardsAdded = 0;
    var cardsUpdated = 0;

    await db.transaction((txn) async {
      for (final group in groups) {
        if (group.name.trim().isEmpty) continue;
        final existing = await txn.query(
          'card_groups',
          columns: ['id'],
          where: 'name = ?',
          whereArgs: [group.name.trim()],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('card_groups', group.toDbMap()..remove('id'));
          groupsAdded++;
        }
      }

      final promoIdByCode = <String, int>{};
      for (final promo in promoCodes) {
        if (promo.code.trim().isEmpty) continue;
        final existingRows = await txn.query(
          'promo_codes',
          where: 'code = ?',
          whereArgs: [promo.code.trim()],
          limit: 1,
        );
        if (existingRows.isEmpty) {
          final id = await txn.insert(
            'promo_codes',
            promo.toDbMap()..remove('id'),
          );
          promoIdByCode[promo.code.trim()] = id;
          promoCodesAdded++;
        } else {
          final existing = PromoCode.fromDbMap(existingRows.first);
          promoIdByCode[promo.code.trim()] = existing.id!;
          final incomingIsNewer = promo.updatedAt.isAfter(existing.updatedAt);
          final shouldUpdate = incomingIsNewer ||
              (existing.accessPin == null && promo.accessPin != null) ||
              (existing.status != PromoCodeStatus.redeemed &&
                  promo.status == PromoCodeStatus.redeemed);
          if (shouldUpdate) {
            final mergedFailed = {
              ...existing.failedCampaigns,
              ...promo.failedCampaigns,
            };
            final resolvedStatus = existing.status == PromoCodeStatus.redeemed ||
                    promo.status == PromoCodeStatus.redeemed
                ? PromoCodeStatus.redeemed
                : (PromoCampaign.activeRedeemCampaigns
                        .every(mergedFailed.contains)
                    ? PromoCodeStatus.exhausted
                    : (incomingIsNewer ? promo.status : existing.status));
            final merged = existing.copyWith(
              accessPin: existing.accessPin ?? promo.accessPin,
              status: resolvedStatus,
              failedCampaigns: mergedFailed,
              redeemedAt: existing.redeemedAt ?? promo.redeemedAt,
              lastError: incomingIsNewer ? promo.lastError : existing.lastError,
              clearLastError: incomingIsNewer && promo.lastError == null,
              notes: existing.notes ?? promo.notes,
              updatedAt:
                  incomingIsNewer ? promo.updatedAt : existing.updatedAt,
            );
            await txn.update(
              'promo_codes',
              merged.toDbMap(),
              where: 'id = ?',
              whereArgs: [existing.id],
            );
            promoCodesUpdated++;
          }
        }
      }

      for (final card in cards) {
        final normalized = GiftCard.normalizeIdentifier(
          card.cardNumber,
          card.cardKind,
        );
        if (normalized.isEmpty) continue;

        final linkedPromoId = card.promoCodeValue != null
            ? promoIdByCode[card.promoCodeValue!.trim()]
            : null;

        final existingRows = await txn.query(
          'gift_cards',
          where: 'card_number = ?',
          whereArgs: [normalized],
          limit: 1,
        );
        if (existingRows.isEmpty) {
          await txn.insert(
            'gift_cards',
            card
                .copyWith(
                  cardNumber: normalized,
                  pin: GiftCard.normalizePin(card.pin, card.cardKind),
                  promoCodeId: linkedPromoId,
                )
                .toDbMap()
              ..remove('id'),
          );
          cardsAdded++;
        } else {
          final existing = GiftCard.fromDbMap(existingRows.first);
          final incomingNewerCheck = card.lastCheckedAt != null &&
              (existing.lastCheckedAt == null ||
                  card.lastCheckedAt!.isAfter(existing.lastCheckedAt!));
          final incomingNewerUpdate = card.updatedAt.isAfter(existing.updatedAt);

          if (incomingNewerCheck || incomingNewerUpdate) {
            final resolvedKind =
                existing.isVoucher || card.isVoucher ? CardKind.voucher : CardKind.giftCard;
            final merged = existing.copyWith(
              cardKind: resolvedKind,
              promoCodeId: existing.promoCodeId ?? linkedPromoId,
              promoCodeValue: existing.promoCodeValue ?? card.promoCodeValue,
              pin: resolvedKind == CardKind.voucher
                  ? ''
                  : (card.pin.isNotEmpty ? card.pin : existing.pin),
              profileId: card.profileId ?? existing.profileId,
              productScope: card.productScope ?? existing.productScope,
              customGroup: card.customGroup ?? existing.customGroup,
              notes: card.notes ?? existing.notes,
              balanceGrosze: resolvedKind == CardKind.voucher
                  ? (incomingNewerUpdate
                      ? (card.balanceGrosze ?? existing.balanceGrosze)
                      : (existing.balanceGrosze ?? card.balanceGrosze))
                  : (incomingNewerCheck
                      ? (card.balanceGrosze ?? existing.balanceGrosze)
                      : (existing.balanceGrosze ?? card.balanceGrosze)),
              balanceIsEstimated: resolvedKind == CardKind.voucher
                  ? false
                  : (incomingNewerCheck
                      ? card.balanceIsEstimated
                      : (incomingNewerUpdate && card.balanceGrosze != null
                          ? card.balanceIsEstimated
                          : existing.balanceIsEstimated)),
              expiresAt: card.expiresAt ?? existing.expiresAt,
              expiresAtRaw: card.expiresAtRaw ?? existing.expiresAtRaw,
              lastCheckedAt: incomingNewerCheck
                  ? card.lastCheckedAt
                  : existing.lastCheckedAt,
              needsRefresh: resolvedKind == CardKind.voucher
                  ? false
                  : (incomingNewerUpdate
                      ? card.needsRefresh
                      : existing.needsRefresh),
              markedUsedAt: incomingNewerUpdate
                  ? (card.markedUsedAt ?? existing.markedUsedAt)
                  : (existing.markedUsedAt ?? card.markedUsedAt),
              isArchived: incomingNewerUpdate
                  ? card.isArchived
                  : existing.isArchived,
              details: incomingNewerCheck && card.details.isNotEmpty
                  ? card.details
                  : (existing.details.isNotEmpty
                      ? existing.details
                      : card.details),
              events: incomingNewerCheck && card.events.isNotEmpty
                  ? card.events
                  : (existing.events.isNotEmpty ? existing.events : card.events),
              walletShareUrl: card.walletShareUrl ?? existing.walletShareUrl,
              walletAppleUrl: card.walletAppleUrl ?? existing.walletAppleUrl,
              walletGoogleUrl:
                  card.walletGoogleUrl ?? existing.walletGoogleUrl,
              redeemInstruction:
                  card.redeemInstruction ?? existing.redeemInstruction,
              updatedAt: incomingNewerUpdate
                  ? card.updatedAt
                  : existing.updatedAt,
            );
            await txn.update(
              'gift_cards',
              merged.toDbMap(),
              where: 'id = ?',
              whereArgs: [existing.id],
            );
            cardsUpdated++;
          }
        }
      }
    });

    return MergeImportStats(
      cardsAdded: cardsAdded,
      cardsUpdated: cardsUpdated,
      promoCodesAdded: promoCodesAdded,
      promoCodesUpdated: promoCodesUpdated,
      groupsAdded: groupsAdded,
    );
  }
}
