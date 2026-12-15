import '../data/promo_product_catalog.dart';
import '../models/gift_card.dart';
import 'zabka_html_parser.dart';

class ParsedVoucherInput {
  const ParsedVoucherInput({
    required this.codes,
    this.valueGrosze,
    this.expiresAt,
    this.detectedPromotion,
    this.looksLikeStructuredMessage = false,
  });

  final List<String> codes;
  final int? valueGrosze;
  final DateTime? expiresAt;
  final String? detectedPromotion;
  final bool looksLikeStructuredMessage;

  bool get hasMetadata =>
      valueGrosze != null || expiresAt != null || detectedPromotion != null;
}

/// Parses either plain voucher code lists (single or multi-line) or full
/// promotional e-mail/SMS text (e.g., Joy by PepsiCo "Pepsi Graj o Szamę").
class VoucherTextParser {
  VoucherTextParser._();

  static final RegExp _explicitCodePattern = RegExp(
    r'(?:twój\s+bon(?:\s+żabka)?|kod\s+bonu|bon\s+żabka|kod\s+rabatowy|twój\s+kod|e-?bon|voucher)\s*[:\-–]\s*([A-Za-z0-9\-]{4,24})',
    caseSensitive: false,
  );

  static final RegExp _valuePattern = RegExp(
    r'(?:o\s+wartości|wartość(?:\s+bonu)?|nominał|bon(?:\s+żabka)?\s+(?:na|za))\s*[:\-]?\s*(\d+(?:[.,]\d{1,2})?)\s*(?:zł|zl|pln)',
    caseSensitive: false,
  );

  static final RegExp _expiryPattern = RegExp(
    r'(?:ważny\s+do|ważność(?:\s+do)?|zrealizuj\s+do|obowiązuje\s+do|do\s+dnia)\s*[:\-]?\s*(\d{1,2}[.\-/]\d{1,2}[.\-/]\d{4}|\d{4}[.\-/]\d{1,2}[.\-/]\d{1,2})',
    caseSensitive: false,
  );

  /// Parses raw pasted text into deduplicated voucher codes and optional metadata.
  static ParsedVoucherInput parse(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const ParsedVoucherInput(codes: []);
    }

    final explicitCodes = <String>[];
    final seen = <String>{};
    for (final match in _explicitCodePattern.allMatches(trimmed)) {
      final candidate = GiftCard.normalizeIdentifier(
        match.group(1) ?? '',
        CardKind.voucher,
      );
      if (candidate.length >= 4 && seen.add(candidate)) {
        explicitCodes.add(candidate);
      }
    }

    int? valueGrosze;
    final valMatch = _valuePattern.firstMatch(trimmed);
    if (valMatch != null) {
      valueGrosze = ZabkaHtmlParser.parseAmountToGrosze(valMatch.group(1)!);
    }

    DateTime? expiresAt;
    final expMatch = _expiryPattern.firstMatch(trimmed);
    if (expMatch != null) {
      expiresAt = ZabkaHtmlParser.parseFlexibleDate(expMatch.group(1));
    }

    String? detectedPromotion;
    final lower = trimmed.toLowerCase();
    if (lower.contains('pepsi') ||
        lower.contains('graj o szam') ||
        lower.contains('joy by pepsico') ||
        trimmed.contains('80412801') ||
        (lower.contains('pizza na wynos') && lower.contains('zapiekanka'))) {
      detectedPromotion = PromoCatalogId.pepsiGrajOSzame.title;
    }

    final looksStructured = explicitCodes.isNotEmpty ||
        valueGrosze != null ||
        expiresAt != null ||
        detectedPromotion != null;

    if (explicitCodes.isNotEmpty) {
      return ParsedVoucherInput(
        codes: explicitCodes,
        valueGrosze: valueGrosze,
        expiresAt: expiresAt,
        detectedPromotion: detectedPromotion,
        looksLikeStructuredMessage: true,
      );
    }

    // Fallback: treat input as a plain list of voucher codes (newline / comma / semicolon / space).
    // When structured email metadata was detected without an explicit prefix, keep line/comma
    // splitting and skip multi-word tokens so prose words aren't mistaken for voucher codes.
    final plainCodes = <String>[];
    final separator =
        looksStructured ? RegExp(r'[\r\n,;]+') : RegExp(r'[\s,;]+');
    for (final token in trimmed.split(separator)) {
      final cleaned = token.trim();
      if (cleaned.isEmpty) continue;
      // Skip obvious prose lines if the user pasted a message without a known prefix.
      if (looksStructured && cleaned.contains(' ')) continue;
      final normalized = GiftCard.normalizeIdentifier(cleaned, CardKind.voucher);
      if (normalized.length >= 4 && seen.add(normalized)) {
        plainCodes.add(normalized);
      }
    }

    return ParsedVoucherInput(
      codes: plainCodes,
      valueGrosze: valueGrosze,
      expiresAt: expiresAt,
      detectedPromotion: detectedPromotion,
      looksLikeStructuredMessage: looksStructured,
    );
  }
}
