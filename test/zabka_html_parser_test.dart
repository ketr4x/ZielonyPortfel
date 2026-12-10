import 'package:flutter_test/flutter_test.dart';
import 'package:zabka_wallet/models/card_profile.dart';
import 'package:zabka_wallet/services/zabka_html_parser.dart';

void main() {
  group('ZabkaHtmlParser', () {
    test('parses details HTML, events HTML, balance, expiry and profileId', () {
      const samplePayload = {
        'profileId': '8a1da1ca-d42b-4da1-b7db-afa8edd35a44',
        'details': '''
          <div class="voucher-details">
            <ul class="voucher-details__list">
              <li class="voucher-details__item">
                <span class="voucher-details__left-text">Aktualne saldo</span>
                <span class="voucher-details__right-text">14,50 zł</span>
              </li>
              <li class="voucher-details__item">
                <span class="voucher-details__left-text">Data ważności</span>
                <span class="voucher-details__right-text">31.12.2026</span>
              </li>
            </ul>
          </div>
        ''',
        'events': '''
          <div class="voucher-operations" data-per-page="5">
            <ul class="voucher-operations__list">
              <li class="voucher-operation-item">
                <span class="voucher-operation-item__title">Zakup w sklepie</span>
                <span class="voucher-operation-item__date">10.12.2026 12:30</span>
                <span class="voucher-operation-item__amount--red">-5,50 zł</span>
                <div class="voucher-operation-item__details">
                  <span class="voucher-operation-item__detail">Żabka Poznań</span>
                </div>
              </li>
              <li class="voucher-operation-item" hidden>
                <span class="voucher-operation-item__title">Aktywacja karty</span>
                <span class="voucher-operation-item__date">01.12.2026 09:00</span>
                <span class="voucher-operation-item__amount--green">+20,00 zł</span>
              </li>
            </ul>
          </div>
        ''',
      };

      final parsed = ZabkaHtmlParser.parseApiPayload(samplePayload);

      expect(parsed.balanceGrosze, 1450);
      expect(parsed.expiresAt, DateTime(2026, 12, 31));
      expect(parsed.profileId, '8a1da1ca-d42b-4da1-b7db-afa8edd35a44');
      expect(
        ZabkaCardProfiles.labelFor(parsed.profileId, null),
        'Kawa',
      );
      expect(parsed.details.length, 2);
      expect(parsed.events.length, 2);
      expect(parsed.events[0].title, 'Zakup w sklepie');
      expect(parsed.events[0].isPositive, isFalse);
      expect(parsed.events[0].details, ['Żabka Poznań']);
      expect(parsed.events[1].title, 'Aktywacja karty');
      expect(parsed.events[1].isPositive, isTrue);
    });

    test('parses Polish and standard currency amounts into grosze', () {
      expect(ZabkaHtmlParser.parseAmountToGrosze('20,00 zł'), 2000);
      expect(ZabkaHtmlParser.parseAmountToGrosze('0,00 PLN'), 0);
      expect(ZabkaHtmlParser.parseAmountToGrosze('1 234,50 zł'), 123450);
      expect(ZabkaHtmlParser.parseAmountToGrosze('-4.99'), -499);
      expect(ZabkaHtmlParser.parseAmountToGrosze('15,5 zł'), 1550);
    });
  });
}
