import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/gift_card.dart';
import 'zabka_html_parser.dart';

enum GamingcardsOutcomeKind {
  redeemed,
  invalidCode,
  alreadyTaken,
  lockedRateLimit,
  wrongAccessPin,
  missingAccessPin,
  error,
}

class GamingcardsRedeemOutcome {
  const GamingcardsRedeemOutcome({
    required this.kind,
    this.card,
    this.usedAccessPin,
    this.message,
  });

  final GamingcardsOutcomeKind kind;
  final GiftCard? card;
  final String? usedAccessPin;
  final String? message;

  bool get isSuccess => kind == GamingcardsOutcomeKind.redeemed && card != null;
}

class GamingcardsApiClient {
  GamingcardsApiClient({http.Client? client}) : _client = client ?? http.Client();

  static final Uri endpointUri =
      Uri.parse('https://gaming.zabka.pl/wp/wp-admin/admin-ajax.php');

  final http.Client _client;

  static final RegExp validCodeRegex = RegExp(r'^[A-Za-z0-9]{10}$');
  static final RegExp validAccessPinRegex = RegExp(r'^[0-9]{6}$');

  /// Runs the full 2-step state machine for a single gaming.zabka.pl promo code.
  ///
  /// [onPersistAccessPin] is awaited BEFORE sending the Step 2a activation POST
  /// so the 6-digit access PIN is durably saved in SQLite even if the network fails mid-call.
  /// Also handles previously-activated codes (`pin_required`, and fallback retry on `taken`)
  /// using [accessPin] or [fallbackDefaultPin].
  Future<GamingcardsRedeemOutcome> redeemCode({
    required String rawCode,
    required String accessPin,
    String? fallbackDefaultPin,
    Future<void> Function(String pinToPersist)? onPersistAccessPin,
    int? promoCodeId,
  }) async {
    final code = rawCode.trim();
    if (!validCodeRegex.hasMatch(code)) {
      return const GamingcardsRedeemOutcome(
        kind: GamingcardsOutcomeKind.invalidCode,
        message: 'Kod musi składać się z dokładnie 10 znaków alfanumerycznych.',
      );
    }

    // STEP 1: Probe code status (honeypot gc_website MUST stay empty).
    final step1 = await _postForm([
      const MapEntry('action', 'gift_card_redeem'),
      const MapEntry('gc_website', ''),
      MapEntry('code', code),
      const MapEntry('access_pin', ''),
      const MapEntry('access_pin_confirm', ''),
    ]);

    if (step1.errorMessage != null) {
      return GamingcardsRedeemOutcome(
        kind: GamingcardsOutcomeKind.error,
        message: step1.errorMessage,
      );
    }

    if (step1.success) {
      return _buildSuccessOutcome(
        step1.data,
        promoCodeId: promoCodeId,
        promoCodeValue: code,
        usedAccessPin: null,
      );
    }

    final step1Code = (step1.data['code'] as String? ?? '').toLowerCase();
    final primaryPin = accessPin.trim();
    final secondaryPin = (fallbackDefaultPin ?? '').trim();
    final effectivePin = validAccessPinRegex.hasMatch(primaryPin)
        ? primaryPin
        : (validAccessPinRegex.hasMatch(secondaryPin) ? secondaryPin : '');

    switch (step1Code) {
      case 'setup_required':
        if (!validAccessPinRegex.hasMatch(effectivePin)) {
          return const GamingcardsRedeemOutcome(
            kind: GamingcardsOutcomeKind.missingAccessPin,
            message:
                'Wymagany 6-cyfrowy PIN dostępu. Ustaw domyślny PIN w Ustawieniach lub wpisz go przy kodzie.',
          );
        }

        // Persist access PIN BEFORE sending activation request!
        if (onPersistAccessPin != null) {
          await onPersistAccessPin(effectivePin);
        }

        final step2a = await _postForm(
          [
            const MapEntry('action', 'gift_card_redeem'),
            const MapEntry('gc_website', ''),
            MapEntry('code', code),
            MapEntry('access_pin', effectivePin),
            MapEntry('access_pin_confirm', effectivePin),
            const MapEntry('consents[]', '0'),
            const MapEntry('consents[]', '1'),
          ],
          cookieHeader: step1.cookieHeader,
        );

        if (step2a.errorMessage != null) {
          return GamingcardsRedeemOutcome(
            kind: GamingcardsOutcomeKind.error,
            usedAccessPin: effectivePin,
            message: step2a.errorMessage,
          );
        }
        if (step2a.success) {
          return _buildSuccessOutcome(
            step2a.data,
            promoCodeId: promoCodeId,
            promoCodeValue: code,
            usedAccessPin: effectivePin,
          );
        }
        return _mapErrorCode(
          (step2a.data['code'] as String? ?? '').toLowerCase(),
          usedAccessPin: effectivePin,
          rawMessage: step2a.data['message'] as String?,
        );

      case 'pin_required':
      case 'taken':
        // If the card was previously activated outside this app, try unlocking it
        // with the user's configured 6-digit PIN (and fallback default PIN if different).
        if (!validAccessPinRegex.hasMatch(effectivePin)) {
          if (step1Code == 'taken') {
            return _mapErrorCode(
              'taken',
              rawMessage: step1.data['message'] as String?,
            );
          }
          return const GamingcardsRedeemOutcome(
            kind: GamingcardsOutcomeKind.missingAccessPin,
            message:
                'Kod był już aktywowany — ustaw domyślny 6-cyfrowy PIN w Ustawieniach lub wpisz go przy tym kodzie.',
          );
        }

        final pinsToTry = <String>[
          effectivePin,
          if (validAccessPinRegex.hasMatch(secondaryPin) &&
              secondaryPin != effectivePin)
            secondaryPin,
        ];

        GamingcardsRedeemOutcome? lastFailure;
        var currentCookies = step1.cookieHeader;

        for (final candidatePin in pinsToTry) {
          final step2b = await _postForm(
            [
              const MapEntry('action', 'gift_card_redeem'),
              const MapEntry('gc_website', ''),
              MapEntry('code', code),
              MapEntry('access_pin', candidatePin),
              const MapEntry('access_pin_confirm', ''),
            ],
            cookieHeader: currentCookies,
          );

          if (step2b.cookieHeader != null && step2b.cookieHeader!.isNotEmpty) {
            currentCookies = step2b.cookieHeader;
          }

          if (step2b.errorMessage != null) {
            return GamingcardsRedeemOutcome(
              kind: GamingcardsOutcomeKind.error,
              usedAccessPin: candidatePin,
              message: step2b.errorMessage,
            );
          }

          if (step2b.success) {
            if (onPersistAccessPin != null) {
              await onPersistAccessPin(candidatePin);
            }
            return _buildSuccessOutcome(
              step2b.data,
              promoCodeId: promoCodeId,
              promoCodeValue: code,
              usedAccessPin: candidatePin,
            );
          }

          final errCode = (step2b.data['code'] as String? ?? '').toLowerCase();
          lastFailure = _mapErrorCode(
            errCode,
            usedAccessPin: candidatePin,
            rawMessage: step2b.data['message'] as String?,
          );

          // Only try the fallback PIN if the server specifically said wrong_pin.
          if (errCode != 'wrong_pin') {
            return lastFailure;
          }
        }

        return lastFailure ??
            _mapErrorCode(
              step1Code,
              rawMessage: step1.data['message'] as String?,
            );

      default:
        return _mapErrorCode(
          step1Code,
          rawMessage: step1.data['message'] as String?,
        );
    }
  }

  GamingcardsRedeemOutcome _mapErrorCode(
    String errorCode, {
    String? usedAccessPin,
    String? rawMessage,
  }) {
    switch (errorCode) {
      case 'taken':
        return GamingcardsRedeemOutcome(
          kind: GamingcardsOutcomeKind.alreadyTaken,
          usedAccessPin: usedAccessPin,
          message: 'Karta została już przypisana do innego użytkownika.',
        );
      case 'locked':
        return GamingcardsRedeemOutcome(
          kind: GamingcardsOutcomeKind.lockedRateLimit,
          usedAccessPin: usedAccessPin,
          message:
              'Zbyt wiele nieudanych prób — blokada po stronie gaming.zabka.pl na 15 minut.',
        );
      case 'invalid':
        return GamingcardsRedeemOutcome(
          kind: GamingcardsOutcomeKind.invalidCode,
          usedAccessPin: usedAccessPin,
          message: 'Nieprawidłowy kod promocyjny.',
        );
      case 'wrong_pin':
        return GamingcardsRedeemOutcome(
          kind: GamingcardsOutcomeKind.wrongAccessPin,
          usedAccessPin: usedAccessPin,
          message:
              'Nieprawidłowy 6-cyfrowy PIN dostępu dla tego kodu. Zmień PIN przy tym kodzie i spróbuj ponownie.',
        );
      default:
        return GamingcardsRedeemOutcome(
          kind: GamingcardsOutcomeKind.error,
          usedAccessPin: usedAccessPin,
          message: rawMessage ??
              'Nieoczekiwana odpowiedź serwera (${errorCode.isEmpty ? 'brak kodu' : errorCode}).',
        );
    }
  }

  GamingcardsRedeemOutcome _buildSuccessOutcome(
    Map<String, dynamic> data, {
    required int? promoCodeId,
    required String promoCodeValue,
    required String? usedAccessPin,
  }) {
    final cardNumber = (data['card_number'] as String? ?? '').trim();
    final pin = (data['pin'] as String? ?? '').trim();
    if (cardNumber.isEmpty) {
      return GamingcardsRedeemOutcome(
        kind: GamingcardsOutcomeKind.error,
        usedAccessPin: usedAccessPin,
        message: 'Serwer zwrócił sukces, ale brak numeru karty w odpowiedzi.',
      );
    }

    final expiresRaw = data['expires_at'] as String?;
    final wallet = data['wallet'] is Map
        ? Map<String, dynamic>.from(data['wallet'] as Map)
        : const <String, dynamic>{};

    final now = DateTime.now();
    final card = GiftCard(
      promoCodeId: promoCodeId,
      promoCodeValue: promoCodeValue,
      cardNumber: cardNumber.replaceAll(RegExp(r'\D'), ''),
      pin: pin.replaceAll(RegExp(r'\D'), ''),
      productScope: 'Gamingcards',
      expiresAt: ZabkaHtmlParser.parseFlexibleDate(expiresRaw),
      expiresAtRaw: expiresRaw,
      walletShareUrl: wallet['share_url'] as String?,
      walletAppleUrl: wallet['apple_url'] as String?,
      walletGoogleUrl: wallet['google_url'] as String?,
      createdAt: now,
      updatedAt: now,
    );

    return GamingcardsRedeemOutcome(
      kind: GamingcardsOutcomeKind.redeemed,
      card: card,
      usedAccessPin: usedAccessPin,
      message: 'Karta odebrana: ${card.formattedCardNumber}',
    );
  }

  /// Sends a proper multipart/form-data payload preserving repeated field names (e.g. consents[]).
  Future<_RawAjaxResponse> _postForm(
    List<MapEntry<String, String>> fields, {
    String? cookieHeader,
  }) async {
    final boundary =
        '----ZabkaWalletBoundary${Random().nextInt(1 << 30).toRadixString(16)}';
    final buffer = StringBuffer();
    for (final entry in fields) {
      buffer.write('--$boundary\r\n');
      buffer.write(
        'Content-Disposition: form-data; name="${entry.key}"\r\n\r\n',
      );
      buffer.write('${entry.value}\r\n');
    }
    buffer.write('--$boundary--\r\n');

    try {
      final headers = <String, String>{
        'Content-Type': 'multipart/form-data; boundary=$boundary',
        'Accept': 'application/json, text/plain, */*',
        'Referer': 'https://gaming.zabka.pl/gamingcards/',
        'Origin': 'https://gaming.zabka.pl',
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      };
      if (cookieHeader != null && cookieHeader.isNotEmpty) {
        headers['Cookie'] = cookieHeader;
      }

      final response = await _client
          .post(
            endpointUri,
            headers: headers,
            body: utf8.encode(buffer.toString()),
          )
          .timeout(const Duration(seconds: 25));

      final nextCookie = _extractCookieHeader(
        response.headers['set-cookie'],
        previous: cookieHeader,
      );

      if (response.statusCode == 429) {
        return _RawAjaxResponse(
          success: false,
          data: const {'code': 'locked'},
          cookieHeader: nextCookie,
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _RawAjaxResponse(
          success: false,
          data: const {},
          errorMessage: 'Błąd HTTP ${response.statusCode} z gaming.zabka.pl.',
          cookieHeader: nextCookie,
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        return _RawAjaxResponse(
          success: false,
          data: const {},
          errorMessage: 'Nieprawidłowa odpowiedź JSON z gaming.zabka.pl.',
          cookieHeader: nextCookie,
        );
      }

      final success = decoded['success'] == true;
      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : <String, dynamic>{};

      return _RawAjaxResponse(
        success: success,
        data: data,
        cookieHeader: nextCookie,
      );
    } catch (e) {
      return _RawAjaxResponse(
        success: false,
        data: const {},
        errorMessage: 'Błąd połączenia z gaming.zabka.pl: $e',
        cookieHeader: cookieHeader,
      );
    }
  }

  static String? _extractCookieHeader(
    String? rawSetCookie, {
    String? previous,
  }) {
    final jar = <String, String>{};
    if (previous != null && previous.isNotEmpty) {
      for (final part in previous.split(';')) {
        final idx = part.indexOf('=');
        if (idx > 0) {
          jar[part.substring(0, idx).trim()] = part.substring(idx + 1).trim();
        }
      }
    }
    if (rawSetCookie != null && rawSetCookie.isNotEmpty) {
      // Split Set-Cookie header safely (commas inside Expires dates don't contain '=' before ';').
      final segments = rawSetCookie.split(RegExp(r',(?=\s*[^;=,\s]+=)'));
      for (final seg in segments) {
        final firstPair = seg.split(';').first.trim();
        final idx = firstPair.indexOf('=');
        if (idx > 0) {
          jar[firstPair.substring(0, idx).trim()] =
              firstPair.substring(idx + 1).trim();
        }
      }
    }
    if (jar.isEmpty) return null;
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  void close() {
    _client.close();
  }
}

class _RawAjaxResponse {
  const _RawAjaxResponse({
    required this.success,
    required this.data,
    this.errorMessage,
    this.cookieHeader,
  });

  final bool success;
  final Map<String, dynamic> data;
  final String? errorMessage;
  final String? cookieHeader;
}
