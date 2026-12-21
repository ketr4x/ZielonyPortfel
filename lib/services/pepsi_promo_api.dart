import 'dart:convert';

import 'package:http/http.dart' as http;

class PepsiParticipationStatus {
  const PepsiParticipationStatus({
    required this.isOpen,
    required this.checkedAt,
    this.errorMessage,
  });

  /// `true` when `participation_open: true`, `false` when closed, `null` on network/parse error.
  final bool? isOpen;
  final DateTime checkedAt;
  final String? errorMessage;

  bool get hasError => errorMessage != null;
}

/// Public, unauthenticated Joy by PepsiCo endpoint for "Pepsi Graj o Szamę" (node/3041).
class PepsiPromoApiClient {
  PepsiPromoApiClient({http.Client? client}) : _client = client ?? http.Client();

  static final Uri participationStatusUri = Uri.parse(
    'https://www.joy-pepsico.eu/pl-pl/api/branded-hero-banner/participation-status/3041',
  );

  final http.Client _client;

  Future<PepsiParticipationStatus> fetchParticipationStatus() async {
    final now = DateTime.now();
    try {
      final response = await _client.get(
        participationStatusUri,
        headers: const {
          'Accept': 'application/json',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return PepsiParticipationStatus(
          isOpen: null,
          checkedAt: now,
          errorMessage: 'HTTP ${response.statusCode} z joy-pepsico.eu',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['participation_open'] is bool) {
        return PepsiParticipationStatus(
          isOpen: decoded['participation_open'] as bool,
          checkedAt: now,
        );
      }

      return PepsiParticipationStatus(
        isOpen: null,
        checkedAt: now,
        errorMessage: 'Nieoczekiwana odpowiedź API Joy.',
      );
    } catch (e) {
      return PepsiParticipationStatus(
        isOpen: null,
        checkedAt: now,
        errorMessage: 'Nie udało się sprawdzić statusu promocji: $e',
      );
    }
  }

  void close() {
    _client.close();
  }
}
