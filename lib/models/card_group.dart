class CardGroup {
  const CardGroup({
    this.id,
    required this.name,
    required this.colorValue,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final int colorValue;
  final DateTime createdAt;

  Map<String, Object?> toDbMap() => {
        if (id != null) 'id': id,
        'name': name,
        'color_value': colorValue,
        'created_at': createdAt.toIso8601String(),
      };

  factory CardGroup.fromDbMap(Map<String, Object?> map) {
    return CardGroup(
      id: map['id'] as int?,
      name: (map['name'] as String?) ?? '',
      colorValue: (map['color_value'] as int?) ?? 0xFF006837,
      createdAt: DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toBackupJson() => {
        'name': name,
        'color_value': colorValue,
        'created_at': createdAt.toIso8601String(),
      };

  factory CardGroup.fromBackupJson(Map<String, dynamic> json) {
    return CardGroup(
      name: (json['name'] as String? ?? '').trim(),
      colorValue: (json['color_value'] as num?)?.toInt() ?? 0xFF006837,
      createdAt: DateTime.tryParse((json['created_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
