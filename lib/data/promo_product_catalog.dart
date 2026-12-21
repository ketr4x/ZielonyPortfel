import '../models/gift_card.dart';

enum PromoCatalogId {
  milkaNussbeisserGaming(
    id: 'milka_gaming',
    title: 'Milka, Nussbeisser czas na Gaming!',
    shortLabel: 'Milka / Gaming (30 zł)',
    nominalText: '30 zł',
    sourceHint: 'gaming.zabka.pl',
    summarySubtitle:
        'Słodycze Milka, Nussbeisser, Oreo, Prince Polo, Delicje + Steam, PS Store, Xbox, Nintendo, Roblox, Epic, Google Play, LoL',
    isVoucherCatalog: false,
    defaultNominalGrosze: 3000,
  ),
  sevenDaysGaming(
    id: '7days_gaming',
    title: '7days czas na Gaming!',
    shortLabel: '7Days Gaming (20 zł)',
    nominalText: '20 zł',
    sourceHint: 'gameticon.com/mondelez',
    summarySubtitle:
        'Rogale 7Days + Allegro, Amazon, Netflix, Zalando, Empik, Apple, Modivo, Multikino, Douglas, Sportano, FlixBus, PS Store, Xbox, Nintendo, Roblox, Epic, Google Play, LoL (bez Steam)',
    isVoucherCatalog: false,
    defaultNominalGrosze: 2000,
  ),
  mondelezMikolaj(
    id: 'mondelez_mikolaj',
    title: 'I Ty możesz zostać Świętym Mikołajem!',
    shortLabel: 'Mikołaj / Mondelez (20 zł)',
    nominalText: '20 zł',
    sourceHint: 'gameticon.com/mikolaj (Żappka)',
    summarySubtitle:
        'Słodycze Milka, Nussbeisser, Oreo, Prince Polo, Delicje, Halls + PS Store, Xbox, Nintendo, Roblox, Epic, Google Play, LoL (bez Steam)',
    isVoucherCatalog: false,
    defaultNominalGrosze: 2000,
    defaultExpiryRaw: '30.01.2027',
    termsUrl: 'https://gameticon.com/mikolaj/',
  ),
  pepsiGrajOSzame(
    id: 'pepsi_graj_o_szame',
    title: 'Pepsi Graj o Szamę',
    shortLabel: 'Pepsi Graj o Szamę',
    nominalText: '10 / 20 zł',
    sourceHint: 'Joy by PepsiCo (Bon Żabka)',
    summarySubtitle:
        'Bon 10 zł lub 20 zł na wybrane produkty gastronomiczne Żabka: Pizza na wynos, Zapiekanki, Tosty, Frytki (na ciepło i chłodzone/mrożone)',
    isVoucherCatalog: true,
    defaultNominalGrosze: 1000,
    defaultExpiryRaw: '30.09.2027',
    termsUrl: PromoProductCatalog.zabkaVouchersTermsUrl,
  );

  const PromoCatalogId({
    required this.id,
    required this.title,
    required this.shortLabel,
    required this.nominalText,
    required this.sourceHint,
    required this.summarySubtitle,
    required this.isVoucherCatalog,
    this.defaultNominalGrosze,
    this.defaultExpiryRaw,
    this.termsUrl,
  });

  final String id;
  final String title;
  final String shortLabel;
  final String nominalText;
  final String sourceHint;
  final String summarySubtitle;
  final bool isVoucherCatalog;
  final int? defaultNominalGrosze;
  final String? defaultExpiryRaw;
  final String? termsUrl;

  static List<PromoCatalogId> get voucherCatalogs =>
      values.where((c) => c.isVoucherCatalog).toList(growable: false);

  static List<PromoCatalogId> get giftCardCatalogs =>
      values.where((c) => !c.isVoucherCatalog).toList(growable: false);
}

class PromoProductItem {
  const PromoProductItem({
    required this.name,
    required this.indexCode,
    required this.category,
    this.ean,
    this.nominalGrosze,
  });

  final String name;
  final String indexCode;
  final String category;
  final String? ean;

  /// Optional fixed face value in grosze for gift cards (e.g. 5000 = 50 zł),
  /// useful to prefill the payment planner when tapping a product.
  final int? nominalGrosze;
}

class PromoProductCatalog {
  PromoProductCatalog._();

  static const String milkaProfileUuid = '9192ce4a-00db-45e1-bfa5-6afcb3bded6d';
  static const String zabkaVouchersTermsUrl =
      'https://www.zabka.pl/wygodne-uslugi/bony-towarowe-zabka';
  static const String defaultVoucherRedeemRules =
      'Bon do jednorazowego wykorzystania. Gdy wartość zakupu przekracza nominał, dopłać różnicę gotówką lub kartą; gdy jest niższa, reszta nie jest wydawana.';

  static const Set<String> _legacyDefaultVoucherRedeemRules = {
    'Bon do jednorazowego wykorzystania. Poinformuj sprzedawcę przed płatnością. Gdy wartość zakupu przekracza nominał, dopłać różnicę gotówką lub kartą; gdy jest niższa, reszta nie jest wydawana.',
    'Bon do jednorazowego wykorzystania. Poinformuj sprzedawcę przed płatnością. Gdy wartość zakupu przekracza nominał, dopłać różnicę gotówką lub kartą; gdy jest niższa, reszta nie jest wydawana. Nie działa w Żabka Nano i sklepie mobilnym Żabka.',
  };

  static bool isDefaultVoucherRedeemRules(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return true;
    return trimmed == defaultVoucherRedeemRules ||
        _legacyDefaultVoucherRedeemRules.contains(trimmed);
  }

  static String displayVoucherRedeemRules(String? raw) {
    if (isDefaultVoucherRedeemRules(raw)) {
      return defaultVoucherRedeemRules;
    }
    return raw!.trim();
  }

  /// Resolves which promotional product catalog applies to a given [GiftCard].
  static PromoCatalogId? resolveForCard(GiftCard card) {
    final scope = (card.productScope ?? '').toLowerCase();
    final profile = (card.profileId ?? '').toLowerCase();
    final notes = (card.notes ?? '').toLowerCase();

    // Respect explicit manual override to universal card.
    if (scope.contains('uniwersal')) {
      return null;
    }

    if (scope.contains('pepsi') ||
        scope.contains('graj o szam') ||
        scope.contains('szamę') ||
        scope.contains('szame') ||
        notes.contains('graj o szam')) {
      return PromoCatalogId.pepsiGrajOSzame;
    }

    if (scope.contains('mikołaj') ||
        scope.contains('mikolaj') ||
        scope.contains('mondelez') ||
        scope.contains('świątecz') ||
        scope.contains('swiatecz') ||
        notes.contains('mikołaj') ||
        notes.contains('mikolaj')) {
      return PromoCatalogId.mondelezMikolaj;
    }

    if (scope.contains('7days') ||
        scope.contains('7 days') ||
        scope.contains('gameticon') ||
        notes.contains('7days')) {
      return PromoCatalogId.sevenDaysGaming;
    }

    if (profile == milkaProfileUuid ||
        scope.contains('milka') ||
        scope.contains('nussbeisser') ||
        scope.contains('gamingcards') ||
        scope.contains('gaming')) {
      return PromoCatalogId.milkaNussbeisserGaming;
    }

    return null;
  }

  /// Resolves a voucher promotion catalog from a free-text promotion name.
  static PromoCatalogId? resolveVoucherPromotionByName(String? name) {
    if (name == null || name.trim().isEmpty) return null;
    final lower = name.trim().toLowerCase();
    for (final cat in PromoCatalogId.voucherCatalogs) {
      if (lower == cat.title.toLowerCase() ||
          lower == cat.shortLabel.toLowerCase() ||
          lower == cat.id) {
        return cat;
      }
    }
    if (lower.contains('pepsi') ||
        lower.contains('graj o szam') ||
        lower.contains('szamę') ||
        lower.contains('szame')) {
      return PromoCatalogId.pepsiGrajOSzame;
    }
    return null;
  }

  static List<PromoProductItem> productsFor(PromoCatalogId catalog) {
    return switch (catalog) {
      PromoCatalogId.milkaNussbeisserGaming => milkaNussbeisserProducts,
      PromoCatalogId.sevenDaysGaming => sevenDaysProducts,
      PromoCatalogId.mondelezMikolaj => mondelezMikolajProducts,
      PromoCatalogId.pepsiGrajOSzame => pepsiGrajOSzameProducts,
    };
  }

  /// Searches across both catalogs and returns which catalogs allow matching products.
  static List<({PromoCatalogId catalog, PromoProductItem item})> searchAll(
    String query,
  ) {
    final q = query.trim().toLowerCase();
    final results = <({PromoCatalogId catalog, PromoProductItem item})>[];
    for (final catalog in PromoCatalogId.values) {
      for (final item in productsFor(catalog)) {
        if (q.isEmpty ||
            item.name.toLowerCase().contains(q) ||
            item.indexCode.contains(q) ||
            (item.ean?.contains(q) ?? false) ||
            item.category.toLowerCase().contains(q)) {
          results.add((catalog: catalog, item: item));
        }
      }
    }
    return results;
  }

  /// Shared 121 Mondelez sweets eligible in both "Milka, Nussbeisser czas na Gaming!"
  /// and "I Ty możesz zostać Świętym Mikołajem!" (Załącznik nr 3, poz. 1–121).
  static const List<PromoProductItem> _mondelezSweetsProducts = [
    // --- Słodycze Mondelez ---
    PromoProductItem(name: 'DROPSY HALLS HONEY LEMON 33,5G', indexCode: '10000714', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA NUSSBEISSER 100G', indexCode: '10000974', category: 'Słodycze'),
    PromoProductItem(name: 'DROPSY HALLS COOLWAVE 33,5G', indexCode: '10007153', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA DELICJE POMAR 147G', indexCode: '10900412', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA DELICJE WIŚNIOWE 147G', indexCode: '10900413', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA DELICJE MALINOWE 147G', indexCode: '10901542', category: 'Słodycze'),
    PromoProductItem(name: 'DROPSY HALLS EXTRA STRONG 33,5G', indexCode: '10902717', category: 'Słodycze'),
    PromoProductItem(name: 'BATON 3 BIT 46G', indexCode: '10905717', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO CLASSIC 17,5G', indexCode: '10905718', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO CLASSIC 35G', indexCode: '10905719', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA YOGHURT 100G', indexCode: '10905724', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAPPY COW 100G', indexCode: '10905725', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAZELNUT 100G', indexCode: '10905726', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALPINE MILK 100G', indexCode: '10905727', category: 'Słodycze'),
    PromoProductItem(name: 'BOMBONIERKA ALPEJSKIE MLECZ WANIL 330G', indexCode: '10908902', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA PETITKI LUBIS Z CZEK 30G', indexCode: '10914760', category: 'Słodycze'),
    PromoProductItem(name: 'DROPSY HALLS LIME 33,5G', indexCode: '10917277', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO CLASSIC XXL 50G', indexCode: '10917442', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA PIEGUSKI Z CZEKOLADĄ 135G', indexCode: '10917475', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA PETITKI LUBISIE MLECZNE 30G', indexCode: '10917710', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA PIEGUSKI Z ORZECHAMI 135G', indexCode: '10917711', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA DELICJE POMARAŃCZOWE 294G', indexCode: '10920494', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA DELICJE WIŚNIOWE 294G', indexCode: '10920500', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO ORZECH XXL 50G', indexCode: '10920535', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA WHITE 100G', indexCode: '10922260', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO MLECZNE XXL 50G', indexCode: '10922264', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL MILKA CHOCO 30G', indexCode: '10928025', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO 176G', indexCode: '10928275', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA MALINOWA 100G', indexCode: '10928754', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA STRAWBERRY YOGHURT 100G', indexCode: '10929120', category: 'Słodycze'),
    PromoProductItem(name: 'BOMBONIERKA ALPEJSKIE MLECZKO ŚMIET 330G', indexCode: '10929133', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA TOFFEE WHOLENUTS 300G', indexCode: '10929633', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA NUSSBEISSER 220G', indexCode: '10930874', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA CARAMEL 100G', indexCode: '10931580', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA OREO 100G', indexCode: '10931685', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA DAIM 100G', indexCode: '10931687', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CAKE&CHOCO 175G', indexCode: '10934354', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA BUBBLY WHITE 95G', indexCode: '10936605', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA LU 87G', indexCode: '10975891', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA BUBBLY MILK 90G', indexCode: '10975893', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA OREO 300G', indexCode: '10976434', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA CHOCO JELLY 250G', indexCode: '10976436', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKO MILKA CAKE&CHOCO 35G', indexCode: '10980209', category: 'Słodycze'),
    PromoProductItem(name: 'BATON MILKA OREO 37G', indexCode: '10984153', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA CHIPS AHOY 100G', indexCode: '10984568', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOC&CHOC 150G', indexCode: '10984932', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO DOUBLE 170G', indexCode: '10985609', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA SENSATION SOFT CHOCO 156G', indexCode: '10985993', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO KOKOS XXL 50G', indexCode: '10986060', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA PEANUT CARMEL 276G', indexCode: '10987284', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA SENSATION CHOCO 156G', indexCode: '10987564', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO STICKS 112G', indexCode: '10989756', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA Z ORZECHAMI 270G', indexCode: '10990823', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA Z CIASTK. OREO 92G', indexCode: '12000323', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA PEANUT CRISP CARAMEL 90G', indexCode: '12000342', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO CHOCO BROWNIE 176G', indexCode: '12000499', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO WAFER 150G', indexCode: '12000728', category: 'Słodycze'),
    PromoProductItem(name: 'BATON MILKA CHOCO BROWNIE 50G', indexCode: '12003154', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA MILKINIS 87,5G', indexCode: '12003315', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALPINE MILK 270G', indexCode: '12003607', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO MILK CHOCO 246G', indexCode: '12003703', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA OREO WHITE 100G', indexCode: '12006098', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA XL COOKIE CHOCO 184G', indexCode: '12006846', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKO MILKA OREO SENSATIONS 52G', indexCode: '12007529', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO GRAIN 126G', indexCode: '12007745', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO GOLDEN 176G', indexCode: '12008182', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO TRIO 150G', indexCode: '12008612', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO XXL BLACK 50G', indexCode: '12011255', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA OREO STRAWBERRY 92G', indexCode: '12011729', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA NUTTY CHOCO WAFER 270G', indexCode: '12012697', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA CHOCOLATE DESSERT 100G', indexCode: '12013390', category: 'Słodycze'),
    PromoProductItem(name: 'DROPSY HALLS ENERGY ICE TEA 32G', indexCode: '12013397', category: 'Słodycze'),
    PromoProductItem(name: 'BATON 3 BIT NUT NEW 46G', indexCode: '12013398', category: 'Słodycze'),
    PromoProductItem(name: 'DROPSY HALLS ENERGY COLA 32G', indexCode: '12013415', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO BROOKIE 132G', indexCode: '12014868', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO SALTED CARAMEL XXL', indexCode: '12014869', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA HOLENDERSKIE W CZEKOLADZIE 170G', indexCode: '12016523', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA SENSATIONS OREO 156G', indexCode: '12017441', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA GINGERBREAD 300G', indexCode: '12017815', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAZELNUT CREME 85G', indexCode: '12018276', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA BUBBLY CAPPUCCINO 97G', indexCode: '12018655', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA BUBBLY COCONUT 97G', indexCode: '12018665', category: 'Słodycze'),
    PromoProductItem(name: 'ROGAL MILKA Z NADZ. CZEKOLADOWYM 50G', indexCode: '12021567', category: 'Słodycze'),
    PromoProductItem(name: 'ROGAL MILKA Z NADZ. WANILIOWYM 50G', indexCode: '12022078', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA LOTUS BISCOFF 90G', indexCode: '12022089', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO BISCUITS 150G', indexCode: '12022127', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAZELNUT 90G', indexCode: '12022129', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALPINE MILK 90G', indexCode: '12022173', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALPINE MILK 250G', indexCode: '12022174', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAPPY COW 90G', indexCode: '12022270', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA RAISIN&NUT 90G', indexCode: '12022279', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA XL COOKIES NUT 184G', indexCode: '12022286', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA WHITE 90G', indexCode: '12022305', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA Z ORZECHAMI 250G', indexCode: '12022306', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO ODROBINA CZEKOLADY', indexCode: '12022667', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALPINE MILK 45G', indexCode: '12022859', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA HAZELNUT 45G', indexCode: '12022914', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKO MILKA SENSATIONS 52G', indexCode: '12022923', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO DOUBLE 157G', indexCode: '12023261', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO GOLDEN 154G', indexCode: '12023280', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO CHOCO BROWNIE 154G', indexCode: '12023288', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO 154G', indexCode: '12023316', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA ALMOND 90G', indexCode: '12023442', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO MLECZNE XXL 45G', indexCode: '12024032', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO ORZECH XXL 45G', indexCode: '12024033', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO SALTED CARAMEL XXL 45G', indexCode: '12024034', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO KOKOS XXL 45G', indexCode: '12024074', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO CLASSIC XXL 45G', indexCode: '12024131', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO BLACK XXL 45G', indexCode: '12024165', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA Z PRAŻONYM RYŻEM 100G', indexCode: '12024852', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO ODROBINA CZEKOLADY 38G', indexCode: '12025663', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO MILKA 45G', indexCode: '12026179', category: 'Słodycze'),
    PromoProductItem(name: 'CZEKOLADA MILKA DAIM 90G', indexCode: '12026634', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA MILKA CHOCO WAFER COCONUT 150G', indexCode: '12027083', category: 'Słodycze'),
    PromoProductItem(name: 'WAFEL PRINCE POLO OREO 45G', indexCode: '12027433', category: 'Słodycze'),
    PromoProductItem(name: 'BOMBONIERKA ALPEJSKIE MLECZKO WANIL 165G', indexCode: '12028603', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKA OREO BTS 157G', indexCode: '12028676', category: 'Słodycze'),
    PromoProductItem(name: 'BOMBONIERKA ALPEJSKIE MLECZKO ŚMIET 165G', indexCode: '12028700', category: 'Słodycze'),
    PromoProductItem(name: 'BATON MILKA MMMAX PEANUT CARAMEL 46G', indexCode: '12029563', category: 'Słodycze'),
    PromoProductItem(name: 'BATON MILKA MMMAX BISCOFF&CARAMEL 45G', indexCode: '12029635', category: 'Słodycze'),
    PromoProductItem(name: 'CIASTKO OREO SPOOKY 154G', indexCode: '12029917', category: 'Słodycze'),
  ];

  /// Steam Wallet cards eligible in "Milka, Nussbeisser czas na Gaming!" (NOT in Mikołaj / Mondelez).
  static const List<PromoProductItem> _steamWalletProducts = [
    PromoProductItem(name: 'Steam Wallet 25 PLN', indexCode: '80210772', category: 'Gaming', nominalGrosze: 2500),
    PromoProductItem(name: 'Steam Wallet 40 PLN', indexCode: '80210773', category: 'Gaming', nominalGrosze: 4000),
    PromoProductItem(name: 'Steam Wallet 70 PLN', indexCode: '80210774', category: 'Gaming', nominalGrosze: 7000),
    PromoProductItem(name: 'Steam Wallet 110 PLN', indexCode: '80218596', category: 'Gaming', nominalGrosze: 11000),
  ];

  /// Shared 32 gaming gift cards & codes eligible in both "Milka, Nussbeisser czas na Gaming!"
  /// and "I Ty możesz zostać Świętym Mikołajem!" (Załącznik nr 3, poz. 122–153, without Steam).
  static const List<PromoProductItem> _mondelezCommonGamingProducts = [
    // --- Karty podarunkowe Gaming ---
    PromoProductItem(name: 'NINTENDO 70 PLN', indexCode: '80222542', category: 'Gaming', nominalGrosze: 7000),
    PromoProductItem(name: 'NINTENDO 120 PLN', indexCode: '80222335', category: 'Gaming', nominalGrosze: 12000),
    PromoProductItem(name: 'NINTENDO 250 PLN', indexCode: '80222306', category: 'Gaming', nominalGrosze: 25000),
    PromoProductItem(name: 'NINTENDO 370 PLN', indexCode: '80222611', category: 'Gaming', nominalGrosze: 37000),
    PromoProductItem(name: 'NINTENDO 500 PLN', indexCode: '80222500', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'Roblox 50 PLN', indexCode: '80222551', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Roblox 100 PLN', indexCode: '80222345', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'ROBLOX 200 PLN', indexCode: '80228753', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'ROBLOX 350 PLN', indexCode: '80228754', category: 'Gaming', nominalGrosze: 35000),
    PromoProductItem(name: 'ROBLOX 500 PLN', indexCode: '80229286', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'PlayStation Plus PL 37 PLN', indexCode: '80213976', category: 'Gaming', nominalGrosze: 3700),
    PromoProductItem(name: 'PlayStation Store 50 PLN', indexCode: '80202697', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'PlayStation Store 100 PLN', indexCode: '80202698', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'PlayStation Store 200 PLN', indexCode: '80202699', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'PlayStation Store 340 PLN', indexCode: '80213821', category: 'Gaming', nominalGrosze: 34000),
    PromoProductItem(name: 'PlayStation Store 350 PLN', indexCode: '80224978', category: 'Gaming', nominalGrosze: 35000),
    PromoProductItem(name: 'PlayStation Store 500 PLN', indexCode: '80224864', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'PlayStation Store 650 PLN', indexCode: '80225088', category: 'Gaming', nominalGrosze: 65000),
    PromoProductItem(name: 'Sony PSN PoR 50 - 1500 PLN', indexCode: '80230396', category: 'Gaming'),
    PromoProductItem(name: 'Xbox Live R15 20 PLN', indexCode: '80202712', category: 'Gaming', nominalGrosze: 2000),
    PromoProductItem(name: 'Xbox Live R15 50 PLN', indexCode: '80202713', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Xbox Live R15 70 PLN', indexCode: '80202714', category: 'Gaming', nominalGrosze: 7000),
    PromoProductItem(name: 'Xbox Live R15 100 PLN', indexCode: '80202715', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'Xbox Live R15 200 PLN', indexCode: '80202716', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'Google Play Karta Podarunkowa', indexCode: '80218133', category: 'Gaming'),
    PromoProductItem(name: 'Epic Gift Card 50 PLN', indexCode: '80226824', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Epic Gift Card 100 PLN', indexCode: '80226894', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'Epic Gift Card 200 PLN', indexCode: '80226903', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'Epic Gift Card 400 PLN', indexCode: '80226902', category: 'Gaming', nominalGrosze: 40000),
    PromoProductItem(name: 'Epic Gift Card 50 - 600 PLN', indexCode: '80226547', category: 'Gaming'),
    PromoProductItem(name: 'League of Legends 40 PLN', indexCode: '80227889', category: 'Gaming', nominalGrosze: 4000),
    PromoProductItem(name: 'League of Legends 80 PLN', indexCode: '80227468', category: 'Gaming', nominalGrosze: 8000),
  ];

  /// Full list from § 3 ust. 3 of "Regulamin akcji promocyjnej Milka, Nussbeisser czas na Gaming!" (157 items).
  static const List<PromoProductItem> milkaNussbeisserProducts = [
    ..._mondelezSweetsProducts,
    ..._steamWalletProducts,
    ..._mondelezCommonGamingProducts,
  ];

  /// Full list from Załącznik nr 3 of "Regulamin akcji promocyjnej I Ty możesz zostać Świętym Mikołajem!" (153 items).
  static const List<PromoProductItem> mondelezMikolajProducts = [
    ..._mondelezSweetsProducts,
    ..._mondelezCommonGamingProducts,
  ];

  /// Full list from § 3 ust. 3 of "Regulamin akcji promocyjnej 7days czas na Gaming!"
  static const List<PromoProductItem> sevenDaysProducts = [
    // --- Rogale 7 Days ---
    PromoProductItem(name: 'ROGAL 7 DAYS KAKAOWY 60G', indexCode: '10916145', ean: '5201360521210', category: 'Rogale 7Days'),
    PromoProductItem(name: "ROGAL 7 DAY'S MINI 185G KAKAOWY", indexCode: '10917192', ean: '5201360543205', category: 'Rogale 7Days'),
    PromoProductItem(name: 'ROGAL 7 DAYS DOUBLE WANILIA-WIŚ 110G', indexCode: '10988688', ean: '5201360532506', category: 'Rogale 7Days'),
    PromoProductItem(name: 'ROGAL 7 DAYS DOUBLE MAX COCOA-VAN 110G', indexCode: '10988689', ean: '5201360531141', category: 'Rogale 7Days'),
    PromoProductItem(name: 'ROGAL 7 DAYS MAX KAKAO 110G', indexCode: '10988690', ean: '5201360531172', category: 'Rogale 7Days'),
    PromoProductItem(name: 'ROGAL 7 DAYS TRUSKAWKA 60G', indexCode: '12018567', ean: '7622202047602', category: 'Rogale 7Days'),
    PromoProductItem(name: 'ROGAL 7 DAYS MAX OREO 98G', indexCode: '12026446', ean: '7622202267383', category: 'Rogale 7Days'),

    // --- Zakupy, Moda, Podróże ---
    PromoProductItem(name: 'Allegro 50 PLN POR', indexCode: '80210633', ean: '5907222922231', category: 'Zakupy i usługi', nominalGrosze: 5000),
    PromoProductItem(name: 'Allegro 100 PLN POR', indexCode: '80210631', ean: '5907222922248', category: 'Zakupy i usługi', nominalGrosze: 10000),
    PromoProductItem(name: 'Allegro 200 PLN POR', indexCode: '80213155', ean: '5907222922217', category: 'Zakupy i usługi', nominalGrosze: 20000),
    PromoProductItem(name: 'Allegro 500 PLN POR', indexCode: '80229242', ean: '5904512900276', category: 'Zakupy i usługi', nominalGrosze: 50000),
    PromoProductItem(name: 'Amazon 40-500 PLN POR', indexCode: '80211651', ean: '4251890974964', category: 'Zakupy i usługi'),
    PromoProductItem(name: 'Apple Gift Card VAR 20 - 1000 PLN', indexCode: '80213982', ean: '4251972942393', category: 'Zakupy i usługi'),
    PromoProductItem(name: 'eKarta Empik 25 PLN', indexCode: '80212858', ean: '5060380626783', category: 'Zakupy i usługi', nominalGrosze: 2500),
    PromoProductItem(name: 'eKarta Empik 50 PLN', indexCode: '80212888', ean: '5060380626790', category: 'Zakupy i usługi', nominalGrosze: 5000),
    PromoProductItem(name: 'eKarta Empik 100 PLN', indexCode: '80213001', ean: '5060380626806', category: 'Zakupy i usługi', nominalGrosze: 10000),
    PromoProductItem(name: 'eKarta Empik 200 PLN', indexCode: '80213002', ean: '5060380626813', category: 'Zakupy i usługi', nominalGrosze: 20000),
    PromoProductItem(name: 'Zalando VAR 25-350 POR', indexCode: '80220222', ean: '4055276001592', category: 'Zakupy i usługi'),
    PromoProductItem(name: 'Zalando 500 PLN', indexCode: '80230717', ean: '4064705000020', category: 'Zakupy i usługi', nominalGrosze: 50000),
    PromoProductItem(name: 'MODIVO 50 ZŁ', indexCode: '80227093', ean: '5906118600581', category: 'Zakupy i usługi', nominalGrosze: 5000),
    PromoProductItem(name: 'MODIVO 100 ZŁ', indexCode: '80227173', ean: '5906118600536', category: 'Zakupy i usługi', nominalGrosze: 10000),
    PromoProductItem(name: 'MODIVO 200 ZŁ', indexCode: '80227211', ean: '5906118600550', category: 'Zakupy i usługi', nominalGrosze: 20000),
    PromoProductItem(name: 'DOUGLAS 50 zł', indexCode: '80228281', ean: '5903111156879', category: 'Zakupy i usługi', nominalGrosze: 5000),
    PromoProductItem(name: 'DOUGLAS 100 zł', indexCode: '80228291', ean: '5903111156855', category: 'Zakupy i usługi', nominalGrosze: 10000),
    PromoProductItem(name: 'DOUGLAS 200 zł', indexCode: '80228272', ean: '5903111156862', category: 'Zakupy i usługi', nominalGrosze: 20000),
    PromoProductItem(name: 'SPORTANO 50 PLN', indexCode: '80228510', ean: '5903890340988', category: 'Zakupy i usługi', nominalGrosze: 5000),
    PromoProductItem(name: 'SPORTANO 100 PLN', indexCode: '80228572', ean: '5903890340766', category: 'Zakupy i usługi', nominalGrosze: 10000),
    PromoProductItem(name: 'SPORTANO 500 PLN', indexCode: '80228545', ean: '5903890340780', category: 'Zakupy i usługi', nominalGrosze: 50000),
    PromoProductItem(name: 'SPORTANO 1000 PLN', indexCode: '80228581', ean: '5903890340797', category: 'Zakupy i usługi', nominalGrosze: 100000),
    PromoProductItem(name: 'FLIXBUS 20 PLN', indexCode: '80230741', ean: '5905999871394', category: 'Zakupy i usługi', nominalGrosze: 2000),
    PromoProductItem(name: 'FLIXBUS 60 PLN', indexCode: '80230635', ean: '5905999871400', category: 'Zakupy i usługi', nominalGrosze: 6000),
    PromoProductItem(name: 'FLIXBUS 120 PLN', indexCode: '80230722', ean: '5905999871417', category: 'Zakupy i usługi', nominalGrosze: 12000),
    PromoProductItem(name: 'FLIXBUS 240 PLN', indexCode: '80230731', ean: '5905999871424', category: 'Zakupy i usługi', nominalGrosze: 24000),

    // --- Streaming i rozrywka ---
    PromoProductItem(name: 'CDA Premium 25 PLN', indexCode: '80213255', ean: '5907683187521', category: 'Streaming i kino', nominalGrosze: 2500),
    PromoProductItem(name: 'CDA Premium 70 PLN', indexCode: '80213291', ean: '5907683187538', category: 'Streaming i kino', nominalGrosze: 7000),
    PromoProductItem(name: 'Legimi ebooki + audiobooki 1 miesiąc', indexCode: '80214144', ean: '5905427023005', category: 'Streaming i kino'),
    PromoProductItem(name: 'Legimi ebooki + audiobooki 3 miesiące', indexCode: '80214020', ean: '5905427023012', category: 'Streaming i kino'),
    PromoProductItem(name: 'Legimi ebooki + audiobooki 6 miesięcy', indexCode: '80214193', ean: '5905427023029', category: 'Streaming i kino'),
    PromoProductItem(name: 'Legimi ebooki + audiobooki 12 miesięcy', indexCode: '80214211', ean: '5905427023036', category: 'Streaming i kino'),
    PromoProductItem(name: 'Netflix 80-500 PLN', indexCode: '80225611', ean: '4251604173140', category: 'Streaming i kino'),
    PromoProductItem(name: 'MULTIKINO 50 ZŁ', indexCode: '80227212', ean: '5903111156428', category: 'Streaming i kino', nominalGrosze: 5000),
    PromoProductItem(name: 'MULTIKINO 100 ZŁ', indexCode: '80226955', ean: '5903111156404', category: 'Streaming i kino', nominalGrosze: 10000),
    PromoProductItem(name: 'MULTIKINO 200 ZŁ', indexCode: '80227192', ean: '5903111156411', category: 'Streaming i kino', nominalGrosze: 20000),
    PromoProductItem(name: 'MEGOGO optymalny 1M', indexCode: '80225649', ean: '5903890300883', category: 'Streaming i kino'),
    PromoProductItem(name: 'MEGOGO optymalny 3M', indexCode: '80225745', ean: '5903890300890', category: 'Streaming i kino'),
    PromoProductItem(name: 'CANAL PLUS SUPER SPORT 1M', indexCode: '80228491', ean: '5903890340339', category: 'Streaming i kino'),

    // --- Gaming ---
    PromoProductItem(name: 'NINTENDO 70 PLN', indexCode: '80222542', ean: '5051644151677', category: 'Gaming', nominalGrosze: 7000),
    PromoProductItem(name: 'NINTENDO 120 PLN', indexCode: '80222335', ean: '5051644151790', category: 'Gaming', nominalGrosze: 12000),
    PromoProductItem(name: 'NINTENDO 250 PLN', indexCode: '80222306', ean: '5051644151769', category: 'Gaming', nominalGrosze: 25000),
    PromoProductItem(name: 'NINTENDO 370 PLN', indexCode: '80222611', ean: '5051644151738', category: 'Gaming', nominalGrosze: 37000),
    PromoProductItem(name: 'NINTENDO 500 PLN', indexCode: '80222500', ean: '5051644151707', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'Roblox 50 PLN', indexCode: '80222551', ean: '5051644086962', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Roblox 100 PLN', indexCode: '80222345', ean: '5051644086979', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'ROBLOX 200 PLN', indexCode: '80228753', ean: '5051644215089', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'ROBLOX 350 PLN', indexCode: '80228754', ean: '5051644215072', category: 'Gaming', nominalGrosze: 35000),
    PromoProductItem(name: 'ROBLOX 500 PLN', indexCode: '80229286', ean: '5051644215065', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'PlayStation Store 50 PLN', indexCode: '80202697', ean: '4260318069564', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'PlayStation Store 100 PLN', indexCode: '80202698', ean: '4260497360049', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'PlayStation Store 200 PLN', indexCode: '80202699', ean: '4251404506841', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'PlayStation Store 350 PLN', indexCode: '80224978', ean: '4255663377686', category: 'Gaming', nominalGrosze: 35000),
    PromoProductItem(name: 'PlayStation Store 500 PLN', indexCode: '80224864', ean: '4255663377693', category: 'Gaming', nominalGrosze: 50000),
    PromoProductItem(name: 'PlayStation Store 650 PLN', indexCode: '80225088', ean: '4255663377709', category: 'Gaming', nominalGrosze: 65000),
    PromoProductItem(name: 'Sony PSN PoR 50 - 1500 PLN', indexCode: '80230396', ean: '4255839738839', category: 'Gaming'),
    PromoProductItem(name: 'Xbox Live R15 20 PLN', indexCode: '80202712', ean: '889842155532', category: 'Gaming', nominalGrosze: 2000),
    PromoProductItem(name: 'Xbox Live R15 50 PLN', indexCode: '80202713', ean: '889842155549', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Xbox Live R15 70 PLN', indexCode: '80202714', ean: '889842155556', category: 'Gaming', nominalGrosze: 7000),
    PromoProductItem(name: 'Xbox Live R15 100 PLN', indexCode: '80202715', ean: '889842155563', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'Xbox Live R15 200 PLN', indexCode: '80202716', ean: '889842155570', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'Google Play Karta Podarunkowa', indexCode: '80218133', ean: '4251976723417', category: 'Gaming'),
    PromoProductItem(name: 'Epic Gift Card 50 PLN', indexCode: '80226824', ean: '4255839728090', category: 'Gaming', nominalGrosze: 5000),
    PromoProductItem(name: 'Epic Gift Card 100 PLN', indexCode: '80226894', ean: '4255839728106', category: 'Gaming', nominalGrosze: 10000),
    PromoProductItem(name: 'Epic Gift Card 200 PLN', indexCode: '80226903', ean: '4255839728113', category: 'Gaming', nominalGrosze: 20000),
    PromoProductItem(name: 'Epic Gift Card 400 PLN', indexCode: '80226902', ean: '4255839728120', category: 'Gaming', nominalGrosze: 40000),
    PromoProductItem(name: 'Epic Gift Card 50 - 600 PLN', indexCode: '80226547', ean: '4255839728137', category: 'Gaming'),
    PromoProductItem(name: 'League of Legends 40 PLN', indexCode: '80227889', ean: '4251755650217', category: 'Gaming', nominalGrosze: 4000),
    PromoProductItem(name: 'League of Legends 80 PLN', indexCode: '80227468', ean: '4251755650224', category: 'Gaming', nominalGrosze: 8000),
  ];

  /// Full list of 23 eligible Żabka food products for the "Pepsi Graj o Szamę" 10 zł voucher.
  static const List<PromoProductItem> pepsiGrajOSzameProducts = [
    // --- Pizza ---
    PromoProductItem(name: 'PIZZA NA WYNOS MARGHERITA 410G NA CIE MW', indexCode: '80412801', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA NA WYNOS PEPPERONI 412G NA CIEP MW', indexCode: '80412811', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA WYNOS CAPRICCIOSA 480G NA CIEPŁ MW', indexCode: '80413033', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA WYNOS BBQ Z KURCZ 516G NA CIEPŁ MW', indexCode: '80413384', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA NA WYNOS MARGHERITA 410G MW', indexCode: '12020693', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA NA WYNOS PEPPERONI 412G MW', indexCode: '12020760', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA NA WYNOS CAPRICCIOSA 480G MW', indexCode: '12021425', category: 'Pizza'),
    PromoProductItem(name: 'PIZZA NA WYNOS BBQ Z KURCZAKIEM 516G MW', indexCode: '12024757', category: 'Pizza'),

    // --- Zapiekanki ---
    PromoProductItem(name: 'ZAPIEKANKA KURCZAK SER 220G NA CIEPŁO MW', indexCode: '80412473', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA PO ZBÓJU 230G NA CIEPŁO MW', indexCode: '80413011', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA SALAM SER 202G NEW NA CIEP MW', indexCode: '80413651', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA PIECZ SER 205G NEW NA CIEP MW', indexCode: '80413652', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA KURCZAK SER 220G MW', indexCode: '12018989', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA Z PIECZARKAMI I SEREM 205G MW', indexCode: '12026916', category: 'Zapiekanki'),
    PromoProductItem(name: 'ZAPIEKANKA Z SEREM I SALAMI 202G MW', indexCode: '12026957', category: 'Zapiekanki'),

    // --- Tosty ---
    PromoProductItem(name: 'TOST Z PIECZARKAMI I SEREM 185G CHŁOD MW', indexCode: '12026106', category: 'Tosty'),
    PromoProductItem(name: 'TOST Z KURCZAK I BEKON NEW 166G CHŁO MW', indexCode: '12026940', category: 'Tosty'),
    PromoProductItem(name: 'TOST Z SZYNKĄ I SEREM NEW 161G CHŁODZ MW', indexCode: '12026959', category: 'Tosty'),
    PromoProductItem(name: 'TOST Z PIECZARK I SEREM 185G NA CIEP MW', indexCode: '80413481', category: 'Tosty'),
    PromoProductItem(name: 'TOST Z SZYNKĄ I SEREM NEW 161G NA CIE MW', indexCode: '80413681', category: 'Tosty'),
    PromoProductItem(name: 'TOST Z KURCZ I BEKON NEW 166G NA CIEP MW', indexCode: '80413691', category: 'Tosty'),

    // --- Frytki ---
    PromoProductItem(name: 'ZK FRYTKI 150G MROŻ MW', indexCode: '12013239', category: 'Frytki'),
    PromoProductItem(name: 'FRYTKI 150G MW', indexCode: '80411512', category: 'Frytki'),
  ];
}
