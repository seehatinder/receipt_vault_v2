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
  app/                 Theme and GoRouter configuration
  core/                Shared application infrastructure
  data/                Data sources and repository implementations
  domain/              Domain models and use cases
  features/
    splash/
      presentation/    Splash screen
```

The dashboard, receipts, analytics, and settings routes currently use
placeholder screens. The core folders are scaffolding for upcoming features.

## Dependencies

- `flutter_riverpod` for state management
- `go_router` for navigation
- `fl_chart` for analytics charts
- `image_picker` for receipt image selection
- `google_mlkit_text_recognition` for on-device text recognition
- `intl` for localization and currency/date formatting
- `uuid` for unique identifiers

`google_mlkit_text_recognition` uses native ML Kit integrations and is intended
for Android and iOS; it does not provide Web OCR. Keep platform-specific OCR
implementation out of shared UI code and provide a separate Web-compatible
approach if OCR is required in the browser.
