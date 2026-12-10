# ReceiptVault

ReceiptVault is a cross-platform Flutter app for personal, business, and family
receipt analytics. Its visual identity uses Interac Gold and a light Material 3
design. The splash screen introduces the app and then opens the dashboard.

## Requirements

- Flutter SDK compatible with Dart `^3.14.2`
- Android Studio and Android SDK for Android builds
- Xcode on macOS for iOS builds
- A modern browser for Web

## Run the app

```shell
flutter pub get
flutter run
```

Choose a connected device or browser with `flutter devices`, then pass its ID
with `flutter run -d <device-id>` if needed.

## Build

```shell
flutter build apk
flutter build ios
flutter build web
```

Building iOS requires macOS and Xcode.

## Verify

```shell
flutter analyze
flutter test
```

## Project structure

```text
lib/
  app/                 Theme, GoRouter configuration, persistent tab shell
  core/                Shared application infrastructure
  data/
    database/          Drift schema, migrations, and local seed data
    repositories/      Profile and family data access
  domain/
    models/            Family roles
    services/          Family permission checks
  features/
    dashboard/         Reactive household member summary
    family/            Invite and manage family members
    profile/           Edit profile and local avatar
    settings/
      presentation/    Left-side settings drawer
    splash/
      presentation/    Splash screen
```

The dashboard, family, and profile are backed by the local Drift database.
Receipts, reports, and capture remain placeholders. The main tabs share a
persistent `StatefulShellRoute` navigation shell. New databases start empty;
create a profile before managing family members. Profile and family updates
are available offline and update active Riverpod streams.

## Dependencies

- `flutter_riverpod` for state management
- `go_router` for navigation
- `drift` and `drift_flutter` for native and browser SQLite storage
- `drift_dev` and `build_runner` to generate database code
- `fl_chart` for analytics charts
- `image_picker` for receipt image selection
- `google_mlkit_text_recognition` for on-device text recognition
- `intl` for localization and currency/date formatting
- `uuid` for unique identifiers

`google_mlkit_text_recognition` uses native ML Kit integrations and is intended
for Android and iOS; it does not provide Web OCR. Keep platform-specific OCR
implementation out of shared UI code and provide a separate Web-compatible
approach if OCR is required in the browser.

Drift Web uses `web/sqlite3.wasm` and `web/drift_worker.js`, version-matched to
the Drift and sqlite3 packages in `pubspec.lock`. These runtime files are
included in Web builds. Regenerate database accessors after changing Drift
tables:

```shell
dart run build_runner build
```
