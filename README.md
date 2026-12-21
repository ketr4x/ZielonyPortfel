# Zielony Portfel

Prosta aplikacja na Androida (Flutter + trochę natywnego Kotlina) do trzymania kart podarunkowych, bonów rabatowych i kodów promocyjnych w jednym miejscu. Wszystko siedzi lokalnie w SQLite, więc przy kasie nie trzeba mieć zasięgu.

> Projekt jest prywatny i nieoficjalny. Nie ma żadnego powiązania z Żabką ani organizatorami promocji.

## Co potrafi

- **Karty i bony offline** - zapis numerów kart, 4-cyfrowych PIN-ów, bonów jednorazowych (bez PIN-u, np. z e-maila), sald, dat ważności, notatek, własnych grup i historii transakcji. Zamiast od razu usuwać, karty można archiwizować.
- **Tryb kasy** - kod kreskowy CODE128 na białym tle (także w dark mode), duży PIN/kod bonu, podbicie jasności ekranu bez wygaszania, zoom kodu po dotknięciu i szybkie oznaczanie użytej karty z odjęciem szacowanego salda (i opcją Cofnij).
- **Kody promocyjne** - wklejanie hurtowe (nowe linie, przecinki, spacje, średniki) z pomijaniem duplikatów:
  - **Gamingcards** (`gaming.zabka.pl`) - automatyczna kolejka HTTP z opóźnieniem między zapytaniami i obsługą 6-cyfrowego PIN-u dostępu.
  - **7Days** (`gameticon.com/mondelez`) - kolejka w WebView z podpowiadaniem kodu i zapisem jednorazowej odpowiedzi JSON od razu po zatwierdzeniu.
  - **Pepsi Graj o Szamę** (`joy-pepsico.eu`) - kolejka kodów spod zawleczek z licznikiem dziennego limitu (10/dzień), sprawdzaniem statusu akcji i ręcznym zapisem wygranych bonów.
  - Błędne kody można przerzucić między Gamingcards i 7Days; jeśli nie zadziałają nigdzie, trafiają do odrzuconych.
- **Odświeżanie sald** - kolejka dla `zabka.pl/karta-zabka/` w natywnym `SafeWebView` (z odzyskiwaniem po crashu renderera). Wpisuje numer i PIN, a po potwierdzeniu weryfikacji parsuje saldo, ważność, profil i historię operacji.
- **Kalkulator płatności** - dobiera karty (maks. 2 na paragon, również dla 1-4 zakupów pod rząd z ponownym użyciem końcówek) tak, żeby jak najwięcej kart zbić do `0,00 zł`. Uwzględnia też jednorazowe bony bez wydawania reszty.
- **Katalog produktów** - przeszukiwalne listy z regulaminów (Milka / Gaming 30 zł, 7Days 20 zł, Mikołaj / Mondelez 20 zł, Pepsi Graj o Szamę), żeby szybko sprawdzić, co przejdzie na danej karcie.
- **Kopie zapasowe JSON** - auto-zapis po zmianach (lokalnie + opcjonalnie do wybranego folderu przez Android SAF), ręczny eksport/udostępnianie oraz import scalający dane bez nadpisywania istniejących kart.

## Struktura

- `lib/models/` - modele (`GiftCard`, `PromoCode`, `CardGroup`, profile kart)
- `lib/data/` - SQLite (`AppDatabase`), repozytorium i katalog produktów
- `lib/services/` - API (Gamingcards, Pepsi), parsery HTML/tekstu bonów, kalkulator płatności, backup, skrypty WebView i bridge natywny
- `lib/state/` - `WalletController`
- `lib/ui/` - motywy (System / Jasny / Ciemny) i ekrany
- `android/.../zielony_portfel/` - `MainActivity.kt` (SAF, jasność ekranu) i `SafeWebView.kt`

## Budowanie

Wymagane: Flutter (stable), JDK 17, Android SDK.

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
```

Gotowy plik wyląduje w `build/app/outputs/flutter-apk/app-release.apk` (do szybkiego buildu pod nowsze telefony można dorzucić `--target-platform android-arm64`).

## Release (GitHub Actions)

Workflow w [`.github/workflows/release.yml`](.github/workflows/release.yml) odpala testy, buduje APK (`arm64-v8a` i `universal`) i wrzuca GitHub Release z `SHA256SUMS.txt` po wypchnięciu tagu `v*`:

```bash
git tag v1.0.3
git push origin v1.0.3
```

Da się go też puścić ręcznie z zakładki Actions. Jeśli chcesz podpisywać release własnym kluczem, ustaw w sekretach repo `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` i `ANDROID_KEY_PASSWORD`.

## Licencja

[MIT](LICENSE)
