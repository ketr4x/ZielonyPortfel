# Zielony Portfel

Aplikacja na Androida (Flutter + natywny Kotlin) do lokalnego zarządzania kartami podarunkowymi i kodami promocyjnymi, z obsługą trybu offline przy kasie, automatycznej/półautomatycznej wymiany kodów, odświeżania sald, doboru kart pod kwotę zakupu oraz kopii zapasowych JSON.

> **Uwaga:** Projekt ma charakter prywatny i nieoficjalny — nie jest powiązany, autoryzowany ani sponsorowany przez Żabka Polska sp. z o.o. ani organizatorów promocji.

## Najważniejsze funkcje

- **Portfel kart offline-first (SQLite WAL)**
  - Przechowywanie numerów kart, 4-cyfrowych PIN-ów, sald (w groszach), dat ważności, profili (`profileId`), własnych grup, notatek oraz historii operacji (`events`).
  - Archiwizacja zamiast przypadkowego trwałego usuwania.
- **Kopia zapasowa bez utraty kuponów**
  - Automatyczny zapis kopii JSON po zmianach do pamięci wewnętrznej oraz do wybranego folderu na urządzeniu (Android Storage Access Framework).
  - Ręczny eksport/udostępnianie pliku `.json` oraz niedestrukcyjny import ze scalaniem.
- **Wymiana kodów promocyjnych**
  - **Masowe wklejanie** kodów (linia po linii) z deduplikacją.
  - **Gamingcards (`gaming.zabka.pl/gamingcards/`)** — w pełni automatyczna kolejka HTTP z konfigurowalnym opóźnieniem (ochrona przed blokadą 15 min), obsługą domyślnego 6-cyfrowego `access_pin` (zapisywanego przed wysłaniem) oraz odzyskiwaniem kodów aktywowanych wcześniej poza aplikacją (`pin_required`).
  - **7Days (`gameticon.com/mondelez/`)** — półautomatyczna kolejka w widocznym WebView z natychmiastowym zapisem jednorazowej odpowiedzi JSON.
  - **Przenoszenie błędnych kodów** między kampaniami oraz automatyczne oznaczanie jako **Odrzucony** (wykluczony ze wszystkich kolejek), gdy kod zawiedzie we wszystkich promocjach.
- **Odświeżanie sald (`zabka.pl/karta-zabka/`)**
  - Kolejkowy tryb półautomatyczny w natywnym `SafeWebView` (Hybrid Composition + automatyczne odzyskiwanie procesu renderera przy `onRenderProcessGone`).
  - Automatyczne parsowanie salda, ważności, historii transakcji i typu karty (`profileId`).
- **Dobór kart do zakupu (max 2 karty / transakcja)**
  - Kalkulator dobierający 1–2 karty na podaną kwotę i kategorię (lub wybrany produkt z regulaminu) tak, aby możliwie dobijać karty do `0,00 zł`, ze wskazaniem dokładnej kolejności skanowania.
- **Katalog produktów z regulaminów promocji**
  - Wbudowana, przeszukiwalna lista dozwolonych produktów (z indeksami i EAN) dla promocji *Milka, Nussbeisser czas na Gaming!* oraz *7days czas na Gaming!*.
- **Tryb kasy i Dark Mode**
  - Pełnoekranowy wektorowy kod kreskowy **CODE128** na białym tle (zawsze czytelny dla skanera, również w trybie ciemnym), duży PIN, maksymalna jasność + brak wygaszania ekranu, szybkie przesuwanie kart i przycisk *„Użyto przy kasie”*.
  - Obsługa motywu **System / Jasny / Ciemny**.

## Architektura projektu

- `lib/models/` — modele danych (`GiftCard`, `PromoCode`, `CardGroup`, mapowanie `ZabkaCardProfiles`).
- `lib/data/` — baza SQLite (`AppDatabase`), interfejs `WalletRepository` oraz katalog produktów (`PromoProductCatalog`).
- `lib/services/` — klient HTTP `GamingcardsApiClient`, parser HTML `ZabkaHtmlParser`, optymalizator płatności `CardPaymentOptimizer`, `BackupService`, `SettingsService`, skrypty WebView oraz `NativeBridge`.
- `lib/state/` — kontroler stanu `WalletController`.
- `lib/ui/` — motywy Material 3 (Light/Dark) oraz ekrany (Karty, Kody, Kasa, Dobierz karty, Katalog produktów, Kolejka WebView, Szczegóły karty, Ustawienia).
- `android/app/src/main/kotlin/dev/ketr4x/zielony_portfel/` — `MainActivity.kt` (Android SAF, kontrola jasności/wakelock) oraz `SafeWebView.kt` (natywny PlatformView WebView z obsługą `onRenderProcessGone`).

## Budowanie i testy

Wymagania: Flutter SDK (stable), JDK 17, Android SDK (API 35/36).

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
```

Zbudowany plik APK trafi do `build/app/outputs/flutter-apk/app-release.apk`.

## Wydawanie nowej wersji (GitHub Release)

W repozytorium skonfigurowano workflow [`.github/workflows/release.yml`](.github/workflows/release.yml):
- Wypchnięcie tagu zaczynającego się od `v` automatycznie uruchamia testy, buduje APK (`arm64-v8a` i `universal`) oraz publikuje **GitHub Release** z sumami `SHA256SUMS.txt`:
  ```bash
  git tag v1.0.0
  git push origin v1.0.0
  ```
- Wydanie można też uruchomić ręcznie z zakładki **Actions → Release Android APK → Run workflow**.
- Opcjonalnie możesz dodać w *Settings → Secrets → Actions* sekrety `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, aby wydania były podpisywane własnym kluczem release.

## Licencja

Projekt udostępniony na licencji [MIT](LICENSE).
