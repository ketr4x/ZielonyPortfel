import 'package:html/parser.dart' as html_parser;

import '../models/gift_card.dart';

class ParsedZabkaBalanceResponse {
  const ParsedZabkaBalanceResponse({
    this.balanceGrosze,
    this.expiresAt,
    this.expiresAtRaw,
    this.profileId,
    this.details = const [],
    this.events = const [],
  });

  final int? balanceGrosze;
  final DateTime? expiresAt;
  final String? expiresAtRaw;
  final String? profileId;
  final List<CardDetailEntry> details;
  final List<CardOperationEvent> events;
}

class ZabkaHtmlParser {
  ZabkaHtmlParser._();

  static ParsedZabkaBalanceResponse parseApiPayload(Map<String, dynamic> json) {
    final detailsHtml = json['details'] as String? ?? '';
    final eventsHtml = json['events'] as String? ?? '';
    final profileId = (json['profileId'] as String?)?.trim();

    final details = parseDetailsHtml(detailsHtml);
    final events = parseEventsHtml(eventsHtml);

    int? balanceGrosze;
    DateTime? expiresAt;
    String? expiresAtRaw;

    for (final entry in details) {
      final lowerLabel = entry.label.toLowerCase();
      if (balanceGrosze == null &&
          (lowerLabel.contains('saldo') ||
              lowerLabel.contains('środki') ||
              lowerLabel.contains('kwota') ||
              lowerLabel.contains('dostępne') ||
              lowerLabel.contains('wartość'))) {
        balanceGrosze = parseAmountToGrosze(entry.value);
      }
      if (expiresAt == null &&
          (lowerLabel.contains('ważn') ||
              lowerLabel.contains('wygas') ||
              lowerLabel.contains('termin') ||
              lowerLabel.contains('do kiedy'))) {
        expiresAtRaw = entry.value;
        expiresAt = parseFlexibleDate(entry.value);
      }
    }

    // Fallback: if labels differ slightly, find the first currency-looking value.
    if (balanceGrosze == null) {
      for (final entry in details) {
        if (entry.value.toLowerCase().contains('zł') ||
            entry.value.toLowerCase().contains('pln')) {
          balanceGrosze = parseAmountToGrosze(entry.value);
          if (balanceGrosze != null) break;
        }
      }
    }

    return ParsedZabkaBalanceResponse(
      balanceGrosze: balanceGrosze,
      expiresAt: expiresAt,
      expiresAtRaw: expiresAtRaw,
      profileId: (profileId != null && profileId.isNotEmpty) ? profileId : null,
      details: details,
      events: events,
    );
  }

  static List<CardDetailEntry> parseDetailsHtml(String rawHtml) {
    if (rawHtml.trim().isEmpty) return const [];
    final doc = html_parser.parseFragment(rawHtml);
    final items = doc.querySelectorAll('.voucher-details__item');
    final result = <CardDetailEntry>[];

    for (final item in items) {
      final left = item
          .querySelector('.voucher-details__left-text')
          ?.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final right = item
          .querySelector('.voucher-details__right-text')
          ?.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if ((left != null && left.isNotEmpty) ||
          (right != null && right.isNotEmpty)) {
        result.add(CardDetailEntry(label: left ?? '', value: right ?? ''));
      }
    }

    return result;
  }

  static List<CardOperationEvent> parseEventsHtml(String rawHtml) {
    if (rawHtml.trim().isEmpty) return const [];
    final doc = html_parser.parseFragment(rawHtml);
    final items = doc.querySelectorAll('.voucher-operation-item');
    final result = <CardOperationEvent>[];

    for (final item in items) {
      final title = item
              .querySelector('.voucher-operation-item__title')
              ?.text
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim() ??
          '';
      final date = item
              .querySelector('.voucher-operation-item__date')
              ?.text
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim() ??
          '';

      final greenEl = item.querySelector('.voucher-operation-item__amount--green');
      final redEl = item.querySelector('.voucher-operation-item__amount--red');
      final fallbackAmountEl =
          item.querySelector('[class*="voucher-operation-item__amount"]');

      final amountEl = greenEl ?? redEl ?? fallbackAmountEl;
      final amountText = amountEl?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      final isPositive = greenEl != null ||
          (redEl == null &&
              !amountText.startsWith('-') &&
              amountText.isNotEmpty);

      final detailNodes = item.querySelectorAll('.voucher-operation-item__detail');
      final details = <String>[];
      for (final node in detailNodes) {
        final txt = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (txt.isNotEmpty) details.add(txt);
      }

      if (title.isNotEmpty || date.isNotEmpty || amountText.isNotEmpty) {
        result.add(
          CardOperationEvent(
            title: title.isNotEmpty ? title : 'Operacja',
            date: date,
            amountText: amountText,
            isPositive: isPositive,
            details: details,
          ),
        );
      }
    }

    return result;
  }

  /// Parses Polish/standard currency strings like "20,00 zł", "1 234,50 PLN", "15.5", "-4,99 zł"
  /// into integer grosze.
  static int? parseAmountToGrosze(String input) {
    final cleaned = input
        .replaceAll('\u00A0', '')
        .replaceAll(' ', '')
        .replaceAll(RegExp(r'(zł|zl|pln)', caseSensitive: false), '')
        .trim();

    final match = RegExp(r'([+-]?\d+)(?:[.,](\d{1,2}))?').firstMatch(cleaned);
    if (match == null) return null;

    final wholeRaw = match.group(1)!;
    final fracRaw = match.group(2) ?? '';
    final negative = wholeRaw.startsWith('-');
    final wholeAbs = int.tryParse(wholeRaw.replaceAll(RegExp(r'[+-]'), ''));
    if (wholeAbs == null) return null;

    final fracPadded = fracRaw.padRight(2, '0').substring(0, 2);
    final fracVal = int.tryParse(fracPadded) ?? 0;
    final total = wholeAbs * 100 + fracVal;
    return negative ? -total : total;
  }

  /// Parses ISO dates ("2026-12-31T23:59:59Z", "2026-12-31") or Polish dates ("31.12.2026", "31-12-2026").
  static DateTime? parseFlexibleDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso;

    final dmyMatch =
        RegExp(r'(\d{1,2})[.\-/](\d{1,2})[.\-/](\d{4})').firstMatch(trimmed);
    if (dmyMatch != null) {
      final day = int.tryParse(dmyMatch.group(1)!);
      final month = int.tryParse(dmyMatch.group(2)!);
      final year = int.tryParse(dmyMatch.group(3)!);
      if (day != null && month != null && year != null) {
        return DateTime(year, month, day);
      }
    }

    final ymdMatch =
        RegExp(r'(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})').firstMatch(trimmed);
    if (ymdMatch != null) {
      final year = int.tryParse(ymdMatch.group(1)!);
      final month = int.tryParse(ymdMatch.group(2)!);
      final day = int.tryParse(ymdMatch.group(3)!);
      if (day != null && month != null && year != null) {
        return DateTime(year, month, day);
      }
    }

    return null;
  }
}
