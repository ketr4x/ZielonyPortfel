import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zabka_wallet/services/gamingcards_api.dart';

void main() {
  group('GamingcardsApiClient', () {
    test(
      'executes setup_required -> persists PIN before step 2a -> sends both consents and empty honeypot',
      () async {
        final callOrder = <String>[];
        final bodies = <String>[];

        final mockClient = MockClient((request) async {
          final body = utf8.decode(request.bodyBytes);
          bodies.add(body);
          callOrder.add('http_${bodies.length}');

          if (bodies.length == 1) {
            return http.Response(
              jsonEncode({
                'success': false,
                'data': {'code': 'setup_required'},
              }),
              200,
            );
          }

          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'card_number': '6012345678901234',
                'pin': '4321',
                'expires_at': '2026-12-31',
                'wallet': {
                  'google_url': 'https://pay.google.com/example',
                  'share_url': 'https://gaming.zabka.pl/share/example',
                },
              },
            }),
            200,
          );
        });

        final api = GamingcardsApiClient(client: mockClient);
        final outcome = await api.redeemCode(
          rawCode: 'ABC1234567',
          accessPin: '654321',
          onPersistAccessPin: (pin) async {
            expect(pin, '654321');
            callOrder.add('persist_pin');
          },
        );

        expect(outcome.isSuccess, isTrue);
        expect(outcome.card!.cardNumber, '6012345678901234');
        expect(outcome.card!.pin, '4321');
        expect(outcome.card!.walletGoogleUrl, 'https://pay.google.com/example');
        // Crucial safety invariant: PIN must be persisted BEFORE step 2a HTTP request!
        expect(callOrder, ['http_1', 'persist_pin', 'http_2']);

        // Verify empty honeypot and both consent values in multipart payload
        expect(bodies[0], contains('name="gc_website"\r\n\r\n\r\n'));
        expect(bodies[1], contains('name="access_pin"\r\n\r\n654321'));
        expect(bodies[1], contains('name="access_pin_confirm"\r\n\r\n654321'));
        expect(bodies[1], contains('name="consents[]"\r\n\r\n0'));
        expect(bodies[1], contains('name="consents[]"\r\n\r\n1'));
      },
    );

    test('handles locked rate limit cleanly', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'success': false,
            'data': {'code': 'locked'},
          }),
          200,
        );
      });

      final api = GamingcardsApiClient(client: mockClient);
      final outcome = await api.redeemCode(
        rawCode: 'ABC1234567',
        accessPin: '123456',
      );

      expect(outcome.kind, GamingcardsOutcomeKind.lockedRateLimit);
    });

    test('handles pin_required followed by wrong_pin', () async {
      var step = 0;
      final mockClient = MockClient((_) async {
        step++;
        if (step == 1) {
          return http.Response(
            jsonEncode({
              'success': false,
              'data': {'code': 'pin_required'},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': false,
            'data': {'code': 'wrong_pin'},
          }),
          200,
        );
      });

      final api = GamingcardsApiClient(client: mockClient);
      final outcome = await api.redeemCode(
        rawCode: 'XYZ9876543',
        accessPin: '000000',
      );

      expect(outcome.kind, GamingcardsOutcomeKind.wrongAccessPin);
    });

    test(
      'unlocks previously activated code on pin_required or taken using default PIN and forwards cookies',
      () async {
        var step = 0;
        String? receivedCookieOnStep2;
        String? persistedPin;

        final mockClient = MockClient((request) async {
          step++;
          if (step == 1) {
            return http.Response(
              jsonEncode({
                'success': false,
                'data': {'code': 'pin_required'},
              }),
              200,
              headers: {'set-cookie': 'PHPSESSID=abc123; path=/'},
            );
          }
          receivedCookieOnStep2 = request.headers['Cookie'];
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'card_number': '6012000011112222',
                'pin': '9876',
              },
            }),
            200,
          );
        });

        final api = GamingcardsApiClient(client: mockClient);
        final outcome = await api.redeemCode(
          rawCode: 'PREV123456',
          accessPin: '',
          fallbackDefaultPin: '123456',
          onPersistAccessPin: (pin) async => persistedPin = pin,
        );

        expect(outcome.isSuccess, isTrue);
        expect(outcome.card!.cardNumber, '6012000011112222');
        expect(receivedCookieOnStep2, contains('PHPSESSID=abc123'));
        expect(persistedPin, '123456');
      },
    );
  });
}
