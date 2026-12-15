enum PromoCampaign {
  sevenDaysGameticon('7days_gameticon', '7Days (Gameticon)'),
  gamingZabka('gaming_zabka', 'Gamingcards (gaming.zabka.pl)'),
  pepsiGrajOSzame('pepsi_graj_o_szame', 'Pepsi Graj o Szamę (Joy)'),
  other('other', 'Inna promocja');

  const PromoCampaign(this.dbValue, this.label);

  final String dbValue;
  final String label;

  /// Campaigns that share interchangeable Mondelez/Żabka code formats and support
  /// cross-campaign move + automatic exhaustion when failing on all of them.
  static const Set<PromoCampaign> activeRedeemCampaigns = {
    PromoCampaign.gamingZabka,
    PromoCampaign.sevenDaysGameticon,
  };

  bool get supportsCrossCampaignMove => activeRedeemCampaigns.contains(this);

  static PromoCampaign fromDb(String? value) {
    for (final c in values) {
      if (c.dbValue == value) return c;
    }
    return PromoCampaign.other;
  }
}

enum PromoCodeStatus {
  pending('pending', 'Oczekuje'),
  redeemed('redeemed', 'Zrealizowany'),
  noWin('no_win', 'Brak wygranej'),
  invalid('invalid', 'Nieprawidłowy'),
  taken('taken', 'Zajęty'),
  error('error', 'Błąd'),
  exhausted('exhausted', 'Odrzucony');

  const PromoCodeStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static PromoCodeStatus fromDb(String? value) {
    for (final s in values) {
      if (s.dbValue == value) return s;
    }
    return PromoCodeStatus.pending;
  }
}

class PromoCode {
  const PromoCode({
    this.id,
    required this.campaign,
    required this.code,
    this.accessPin,
    this.status = PromoCodeStatus.pending,
    this.failedCampaigns = const {},
    this.redeemedAt,
    this.lastError,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final PromoCampaign campaign;
  final String code;
  final String? accessPin;
  final PromoCodeStatus status;

  /// Campaigns where this code has already been confirmed invalid/failed.
  /// Once every active campaign is in this set, status becomes [PromoCodeStatus.exhausted].
  final Set<PromoCampaign> failedCampaigns;
  final DateTime? redeemedAt;
  final String? lastError;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isExhausted =>
      status == PromoCodeStatus.exhausted ||
      PromoCampaign.activeRedeemCampaigns.every(failedCampaigns.contains);

  bool hasFailedOn(PromoCampaign target) => failedCampaigns.contains(target);

  bool canMoveTo(PromoCampaign target) =>
      status != PromoCodeStatus.redeemed &&
      status != PromoCodeStatus.noWin &&
      !isExhausted &&
      campaign != target &&
      campaign.supportsCrossCampaignMove &&
      target.supportsCrossCampaignMove &&
      !failedCampaigns.contains(target);

  PromoCode copyWith({
    int? id,
    PromoCampaign? campaign,
    String? code,
    String? accessPin,
    bool clearAccessPin = false,
    PromoCodeStatus? status,
    Set<PromoCampaign>? failedCampaigns,
    DateTime? redeemedAt,
    bool clearRedeemedAt = false,
    String? lastError,
    bool clearLastError = false,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PromoCode(
      id: id ?? this.id,
      campaign: campaign ?? this.campaign,
      code: code ?? this.code,
      accessPin: clearAccessPin ? null : (accessPin ?? this.accessPin),
      status: status ?? this.status,
      failedCampaigns: failedCampaigns ?? this.failedCampaigns,
      redeemedAt: clearRedeemedAt ? null : (redeemedAt ?? this.redeemedAt),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static String encodeFailedCampaigns(Set<PromoCampaign> set) {
    final sorted = set.map((c) => c.dbValue).toList()..sort();
    return sorted.join(',');
  }

  static Set<PromoCampaign> decodeFailedCampaigns(Object? raw) {
    if (raw is List) {
      return raw
          .map((e) => PromoCampaign.fromDb(e.toString()))
          .where((c) => c != PromoCampaign.other)
          .toSet();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .map(PromoCampaign.fromDb)
          .where((c) => c != PromoCampaign.other)
          .toSet();
    }
    return const {};
  }

  Map<String, Object?> toDbMap() {
    return {
      if (id != null) 'id': id,
      'campaign': campaign.dbValue,
      'code': code,
      'access_pin': accessPin,
      'status': status.dbValue,
      'failed_campaigns': encodeFailedCampaigns(failedCampaigns),
      'redeemed_at': redeemedAt?.toIso8601String(),
      'last_error': lastError,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory PromoCode.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now();
    return PromoCode(
      id: map['id'] as int?,
      campaign: PromoCampaign.fromDb(map['campaign'] as String?),
      code: (map['code'] as String?) ?? '',
      accessPin: map['access_pin'] as String?,
      status: PromoCodeStatus.fromDb(map['status'] as String?),
      failedCampaigns: decodeFailedCampaigns(map['failed_campaigns']),
      redeemedAt: _parseDate(map['redeemed_at']),
      lastError: map['last_error'] as String?,
      notes: map['notes'] as String?,
      createdAt: _parseDate(map['created_at']) ?? now,
      updatedAt: _parseDate(map['updated_at']) ?? now,
    );
  }

  Map<String, dynamic> toBackupJson() => {
        'campaign': campaign.dbValue,
        'code': code,
        'access_pin': accessPin,
        'status': status.dbValue,
        'failed_campaigns': failedCampaigns.map((c) => c.dbValue).toList(),
        'redeemed_at': redeemedAt?.toIso8601String(),
        'last_error': lastError,
        'notes': notes,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory PromoCode.fromBackupJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return PromoCode(
      campaign: PromoCampaign.fromDb(json['campaign'] as String?),
      code: (json['code'] as String? ?? '').trim(),
      accessPin: json['access_pin'] as String?,
      status: PromoCodeStatus.fromDb(json['status'] as String?),
      failedCampaigns: decodeFailedCampaigns(json['failed_campaigns']),
      redeemedAt: _parseDate(json['redeemed_at']),
      lastError: json['last_error'] as String?,
      notes: json['notes'] as String?,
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
}
