import 'package:flutter/material.dart';

class ZabkaCardProfile {
  const ZabkaCardProfile({
    required this.uuid,
    required this.slug,
    required this.label,
    required this.color,
    required this.icon,
  });

  final String uuid;
  final String slug;
  final String label;
  final Color color;
  final IconData icon;
}

class ZabkaCardProfiles {
  ZabkaCardProfiles._();

  static const Map<String, ZabkaCardProfile> byUuid = {
    '626fa1a9-d93c-4873-9429-ee1a6e373ae9': ZabkaCardProfile(
      uuid: '626fa1a9-d93c-4873-9429-ee1a6e373ae9',
      slug: 'menu-card',
      label: 'Menu',
      color: Color(0xFF007A3D),
      icon: Icons.restaurant_menu,
    ),
    'f397e048-d06b-4d16-a9d7-7069e89fa009': ZabkaCardProfile(
      uuid: 'f397e048-d06b-4d16-a9d7-7069e89fa009',
      slug: 'universal-card',
      label: 'Karta uniwersalna',
      color: Color(0xFF006837),
      icon: Icons.credit_card,
    ),
    '8a1da1ca-d42b-4da1-b7db-afa8edd35a44': ZabkaCardProfile(
      uuid: '8a1da1ca-d42b-4da1-b7db-afa8edd35a44',
      slug: 'coffee-card',
      label: 'Kawa',
      color: Color(0xFF6D4C41),
      icon: Icons.coffee,
    ),
    'bdad3aef-0360-484b-bf97-4c9b63a6731d': ZabkaCardProfile(
      uuid: 'bdad3aef-0360-484b-bf97-4c9b63a6731d',
      slug: 'dzik',
      label: 'Dzik',
      color: Color(0xFF263238),
      icon: Icons.bolt,
    ),
    'ac9d0044-c8a7-468f-a9a3-64d894f1170b': ZabkaCardProfile(
      uuid: 'ac9d0044-c8a7-468f-a9a3-64d894f1170b',
      slug: 'pizza',
      label: 'Pizza',
      color: Color(0xFFD84315),
      icon: Icons.local_pizza,
    ),
    '9192ce4a-00db-45e1-bfa5-6afcb3bded6d': ZabkaCardProfile(
      uuid: '9192ce4a-00db-45e1-bfa5-6afcb3bded6d',
      slug: 'milka',
      label: 'Milka',
      color: Color(0xFF6A1B9A),
      icon: Icons.cookie,
    ),
    '28044d43-139a-40d9-b374-36fdcdeaac7e': ZabkaCardProfile(
      uuid: '28044d43-139a-40d9-b374-36fdcdeaac7e',
      slug: 'hot-dog',
      label: 'Hot-dog',
      color: Color(0xFFEF6C00),
      icon: Icons.fastfood,
    ),
    '990b854f-a0e2-4a98-a035-2568ede4d702': ZabkaCardProfile(
      uuid: '990b854f-a0e2-4a98-a035-2568ede4d702',
      slug: 'haribo',
      label: 'Haribo',
      color: Color(0xFFC62828),
      icon: Icons.celebration,
    ),
  };

  static ZabkaCardProfile? resolve(String? profileId) {
    if (profileId == null || profileId.trim().isEmpty) return null;
    return byUuid[profileId.trim().toLowerCase()];
  }

  static String labelFor(String? profileId, String? fallbackScope) {
    final profile = resolve(profileId);
    if (profile != null) return profile.label;
    if (fallbackScope != null && fallbackScope.trim().isNotEmpty) {
      return fallbackScope.trim();
    }
    return 'Inna / nieznana';
  }

  static bool _isMikolajScope(String scope) {
    return scope.contains('mikołaj') ||
        scope.contains('mikolaj') ||
        scope.contains('mondelez') ||
        scope.contains('świątecz') ||
        scope.contains('swiatecz');
  }

  static Color colorFor(
    String? profileId,
    String? fallbackScope, {
    bool isVoucher = false,
  }) {
    final scope = (fallbackScope ?? '').toLowerCase();
    if (_isMikolajScope(scope)) return const Color(0xFFB71C1C);
    final profile = resolve(profileId);
    if (profile != null) return profile.color;
    if (scope.contains('pepsi') || scope.contains('szam')) {
      return const Color(0xFF004B93);
    }
    if (scope.contains('7days')) return const Color(0xFF1565C0);
    if (scope.contains('gaming')) return const Color(0xFF00838F);
    if (scope.contains('milka')) return const Color(0xFF6A1B9A);
    if (isVoucher) return const Color(0xFF00695C);
    return const Color(0xFF2E7D32);
  }

  static IconData iconFor(
    String? profileId,
    String? fallbackScope, {
    bool isVoucher = false,
  }) {
    final scope = (fallbackScope ?? '').toLowerCase();
    if (_isMikolajScope(scope)) return Icons.redeem;
    final profile = resolve(profileId);
    if (profile != null) return profile.icon;
    if (scope.contains('pepsi') || scope.contains('szam')) {
      return Icons.local_pizza;
    }
    if (scope.contains('7days')) return Icons.bakery_dining;
    if (scope.contains('gaming')) return Icons.sports_esports;
    if (isVoucher) return Icons.local_offer;
    return Icons.card_giftcard;
  }
}
