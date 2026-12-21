import 'dart:convert';

import '../data/promo_product_catalog.dart';
import 'card_profile.dart';

enum CardKind {
  giftCard('gift_card', 'Karta podarunkowa'),
  voucher('voucher', 'Bon rabatowy');

  const CardKind(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static CardKind fromDb(String? value) {
    for (final k in values) {
      if (k.dbValue == value) return k;
    }
    return CardKind.giftCard;
  }
}

class CardDetailEntry {
  const CardDetailEntry({required this.label, required this.value});

  final String label;
  final String value;

  Map<String, dynamic> toJson() => {'label': label, 'value': value};

  factory CardDetailEntry.fromJson(Map<String, dynamic> json) {
    return CardDetailEntry(
      label: (json['label'] as String? ?? '').trim(),
      value: (json['value'] as String? ?? '').trim(),
    );
  }
}

class CardOperationEvent {
  const CardOperationEvent({
    required this.title,
    required this.date,
    required this.amountText,
    required this.isPositive,
    this.details = const [],
  });

  final String title;
  final String date;
  final String amountText;
  final bool isPositive;
  final List<String> details;

  Map<String, dynamic> toJson() => {
        'title': title,
        'date': date,
        'amountText': amountText,
        'isPositive': isPositive,
        'details': details,
      };

  factory CardOperationEvent.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    return CardOperationEvent(
      title: (json['title'] as String? ?? '').trim(),
      date: (json['date'] as String? ?? '').trim(),
      amountText: (json['amountText'] as String? ?? '').trim(),
      isPositive: json['isPositive'] == true,
      details: rawDetails is List
          ? rawDetails.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class GiftCard {
  const GiftCard({
    this.id,
    this.cardKind = CardKind.giftCard,
    this.promoCodeId,
    this.promoCodeValue,
    required this.cardNumber,
    this.pin = '',
    this.profileId,
    this.productScope,
    this.customGroup,
    this.notes,
    this.balanceGrosze,
    this.balanceIsEstimated = false,
    this.expiresAt,
    this.expiresAtRaw,
    this.lastCheckedAt,
    this.needsRefresh = false,
    this.markedUsedAt,
    this.isArchived = false,
    this.details = const [],
    this.events = const [],
    this.walletShareUrl,
    this.walletAppleUrl,
    this.walletGoogleUrl,
    this.redeemInstruction,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final CardKind cardKind;
  final int? promoCodeId;
  final String? promoCodeValue;
  final String cardNumber;
  final String pin;
  final String? profileId;
  final String? productScope;
  final String? customGroup;
  final String? notes;

  /// Balance stored in grosze (100 = 1,00 zł). Null means not checked yet.
  final int? balanceGrosze;

  /// True when [balanceGrosze] was deducted locally at checkout and has not yet
  /// been confirmed via zabka.pl balance refresh.
  final bool balanceIsEstimated;
  final DateTime? expiresAt;
  final String? expiresAtRaw;
  final DateTime? lastCheckedAt;
  final bool needsRefresh;
  final DateTime? markedUsedAt;
  final bool isArchived;
  final List<CardDetailEntry> details;
  final List<CardOperationEvent> events;
  final String? walletShareUrl;
  final String? walletAppleUrl;
  final String? walletGoogleUrl;
  final String? redeemInstruction;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isVoucher => cardKind == CardKind.voucher;

  bool get isSingleUse => isVoucher;

  bool get supportsBalanceRefresh => !isVoucher;

  bool get hasPin => pin.trim().isNotEmpty;

  bool get isDepleted => balanceGrosze != null && balanceGrosze! <= 0;

  static String normalizeIdentifier(String raw, CardKind kind) {
    if (kind == CardKind.voucher) {
      return raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    }
    return raw.replaceAll(RegExp(r'\D'), '');
  }

  static String normalizePin(String raw, CardKind kind) {
    if (kind == CardKind.voucher) return '';
    return raw.replaceAll(RegExp(r'\D'), '');
  }

  /// Whole calendar days from today until [expiresAt] (0 = today, negative = expired).
  int? get daysUntilExpiry {
    if (expiresAt == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expiryDay = DateTime(
      expiresAt!.year,
      expiresAt!.month,
      expiresAt!.day,
    );
    return expiryDay.difference(today).inDays;
  }

  bool get isExpired {
    final days = daysUntilExpiry;
    return days != null && days < 0;
  }

  bool get isExpiringSoon {
    final days = daysUntilExpiry;
    return days != null && days >= 0 && days <= 14;
  }

  PromoCatalogId? get promoCatalog => PromoProductCatalog.resolveForCard(this);

  String get displayType {
    final catalog = promoCatalog;
    if (catalog != null) return catalog.shortLabel;
    if (isVoucher) {
      if (productScope != null && productScope!.trim().isNotEmpty) {
        return productScope!.trim();
      }
      return 'Bon rabatowy Żabka';
    }
    return ZabkaCardProfiles.labelFor(profileId, productScope);
  }

  String get formattedBalance {
    if (balanceGrosze == null) return 'Nieznane';
    final negative = balanceGrosze! < 0;
    final absVal = balanceGrosze!.abs();
    final zl = absVal ~/ 100;
    final gr = (absVal % 100).toString().padLeft(2, '0');
    final prefix = balanceIsEstimated ? '~' : '';
    return '$prefix${negative ? '-' : ''}$zl,$gr zł';
  }

  String get formattedCardNumber {
    if (isVoucher) {
      return cardNumber.trim().toUpperCase();
    }
    final digits = cardNumber.replaceAll(RegExp(r'\s+'), '');
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  GiftCard copyWith({
    int? id,
    CardKind? cardKind,
    int? promoCodeId,
    String? promoCodeValue,
    String? cardNumber,
    String? pin,
    String? profileId,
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
    DateTime? lastCheckedAt,
    bool? needsRefresh,
    DateTime? markedUsedAt,
    bool clearMarkedUsedAt = false,
    bool? isArchived,
    List<CardDetailEntry>? details,
    List<CardOperationEvent>? events,
    String? walletShareUrl,
    String? walletAppleUrl,
    String? walletGoogleUrl,
    String? redeemInstruction,
    bool clearRedeemInstruction = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return GiftCard(
      id: id ?? this.id,
      cardKind: cardKind ?? this.cardKind,
      promoCodeId: promoCodeId ?? this.promoCodeId,
      promoCodeValue: promoCodeValue ?? this.promoCodeValue,
      cardNumber: cardNumber ?? this.cardNumber,
      pin: pin ?? this.pin,
      profileId: profileId ?? this.profileId,
      productScope: productScope ?? this.productScope,
      customGroup: clearCustomGroup ? null : (customGroup ?? this.customGroup),
      notes: clearNotes ? null : (notes ?? this.notes),
      balanceGrosze: balanceGrosze ?? this.balanceGrosze,
      balanceIsEstimated: balanceIsEstimated ?? this.balanceIsEstimated,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      expiresAtRaw:
          clearExpiresAtRaw ? null : (expiresAtRaw ?? this.expiresAtRaw),
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      needsRefresh: needsRefresh ?? this.needsRefresh,
      markedUsedAt:
          clearMarkedUsedAt ? null : (markedUsedAt ?? this.markedUsedAt),
      isArchived: isArchived ?? this.isArchived,
      details: details ?? this.details,
      events: events ?? this.events,
      walletShareUrl: walletShareUrl ?? this.walletShareUrl,
      walletAppleUrl: walletAppleUrl ?? this.walletAppleUrl,
      walletGoogleUrl: walletGoogleUrl ?? this.walletGoogleUrl,
      redeemInstruction: clearRedeemInstruction
          ? null
          : (redeemInstruction ?? this.redeemInstruction),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      if (id != null) 'id': id,
      'card_kind': cardKind.dbValue,
      'promo_code_id': promoCodeId,
      'promo_code_value': promoCodeValue,
      'card_number': cardNumber,
      'pin': pin,
      'profile_id': profileId,
      'product_scope': productScope,
      'custom_group': customGroup,
      'notes': notes,
      'balance_grosze': balanceGrosze,
      'balance_is_estimated': balanceIsEstimated ? 1 : 0,
      'expires_at': expiresAt?.toIso8601String(),
      'expires_at_raw': expiresAtRaw,
      'last_checked_at': lastCheckedAt?.toIso8601String(),
      'needs_refresh': needsRefresh ? 1 : 0,
      'marked_used_at': markedUsedAt?.toIso8601String(),
      'is_archived': isArchived ? 1 : 0,
      'details_json': jsonEncode(details.map((e) => e.toJson()).toList()),
      'events_json': jsonEncode(events.map((e) => e.toJson()).toList()),
      'wallet_share_url': walletShareUrl,
      'wallet_apple_url': walletAppleUrl,
      'wallet_google_url': walletGoogleUrl,
      'redeem_instruction': redeemInstruction,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory GiftCard.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now();
    return GiftCard(
      id: map['id'] as int?,
      cardKind: CardKind.fromDb(map['card_kind'] as String?),
      promoCodeId: map['promo_code_id'] as int?,
      promoCodeValue: map['promo_code_value'] as String?,
      cardNumber: (map['card_number'] as String?) ?? '',
      pin: (map['pin'] as String?) ?? '',
      profileId: map['profile_id'] as String?,
      productScope: map['product_scope'] as String?,
      customGroup: map['custom_group'] as String?,
      notes: map['notes'] as String?,
      balanceGrosze: map['balance_grosze'] as int?,
      balanceIsEstimated: (map['balance_is_estimated'] as int? ?? 0) == 1,
      expiresAt: _parseDate(map['expires_at']),
      expiresAtRaw: map['expires_at_raw'] as String?,
      lastCheckedAt: _parseDate(map['last_checked_at']),
      needsRefresh: (map['needs_refresh'] as int? ?? 0) == 1,
      markedUsedAt: _parseDate(map['marked_used_at']),
      isArchived: (map['is_archived'] as int? ?? 0) == 1,
      details: _decodeDetails(map['details_json']),
      events: _decodeEvents(map['events_json']),
      walletShareUrl: map['wallet_share_url'] as String?,
      walletAppleUrl: map['wallet_apple_url'] as String?,
      walletGoogleUrl: map['wallet_google_url'] as String?,
      redeemInstruction: map['redeem_instruction'] as String?,
      createdAt: _parseDate(map['created_at']) ?? now,
      updatedAt: _parseDate(map['updated_at']) ?? now,
    );
  }

  Map<String, dynamic> toBackupJson() => {
        'card_kind': cardKind.dbValue,
        'promo_code_value': promoCodeValue,
        'card_number': cardNumber,
        'pin': pin,
        'profile_id': profileId,
        'product_scope': productScope,
        'custom_group': customGroup,
        'notes': notes,
        'balance_grosze': balanceGrosze,
        'balance_is_estimated': balanceIsEstimated,
        'expires_at': expiresAt?.toIso8601String(),
        'expires_at_raw': expiresAtRaw,
        'last_checked_at': lastCheckedAt?.toIso8601String(),
        'needs_refresh': needsRefresh,
        'marked_used_at': markedUsedAt?.toIso8601String(),
        'is_archived': isArchived,
        'details': details.map((e) => e.toJson()).toList(),
        'events': events.map((e) => e.toJson()).toList(),
        'wallet_share_url': walletShareUrl,
        'wallet_apple_url': walletAppleUrl,
        'wallet_google_url': walletGoogleUrl,
        'redeem_instruction': redeemInstruction,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory GiftCard.fromBackupJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final rawDetails = json['details'];
    final rawEvents = json['events'];
    return GiftCard(
      cardKind: CardKind.fromDb(json['card_kind'] as String?),
      promoCodeValue: json['promo_code_value'] as String?,
      cardNumber: (json['card_number'] as String? ?? '').trim(),
      pin: (json['pin'] as String? ?? '').trim(),
      profileId: json['profile_id'] as String?,
      productScope: json['product_scope'] as String?,
      customGroup: json['custom_group'] as String?,
      notes: json['notes'] as String?,
      balanceGrosze: (json['balance_grosze'] as num?)?.toInt(),
      balanceIsEstimated: json['balance_is_estimated'] == true,
      expiresAt: _parseDate(json['expires_at']),
      expiresAtRaw: json['expires_at_raw'] as String?,
      lastCheckedAt: _parseDate(json['last_checked_at']),
      needsRefresh: json['needs_refresh'] == true,
      markedUsedAt: _parseDate(json['marked_used_at']),
      isArchived: json['is_archived'] == true,
      details: rawDetails is List
          ? rawDetails
              .whereType<Map>()
              .map((e) => CardDetailEntry.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      events: rawEvents is List
          ? rawEvents
              .whereType<Map>()
              .map((e) =>
                  CardOperationEvent.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      walletShareUrl: json['wallet_share_url'] as String?,
      walletAppleUrl: json['wallet_apple_url'] as String?,
      walletGoogleUrl: json['wallet_google_url'] as String?,
      redeemInstruction: json['redeem_instruction'] as String?,
      createdAt: _parseDate(json['created_at']) ?? now,
      updatedAt: _parseDate(json['updated_at']) ?? now,
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static List<CardDetailEntry> _decodeDetails(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => CardDetailEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  static List<CardOperationEvent> _decodeEvents(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) =>
                CardOperationEvent.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }
}
