# SwipeClean

<p align="center">
  <img src="assets/icon.png" alt="SwipeClean icon" width="140">
</p>

<p align="center">
  Minimalist Flutter app to clean your gallery with Tinder-style swipes.
</p>

## Overview

SwipeClean is a mobile MVP focused on one job: helping you review photos and videos quickly, mark unwanted media, and free storage space without the usual gallery friction.

The app supports:

- Tinder-style swipe review for photos and videos
- Manual keep and discard controls
- Trash review with restore before deletion
- Persistent progress so reviewed items do not come back
- Album filtering
- Giant Hunter mode for large files
- Historical stats for reviewed items and freed space
- English and Spanish app copy with in-app language switching

## Screenshots

### Main review flow

![Main screen](assets/general.png)

### Album and source selection

![Album selection](assets/select.png)

### Trash review

![Trash view](assets/papelera.png)

### Progress and stats

![Progress and stats](assets/progreso.png)

## Tech Stack

- Flutter
- `photo_manager`
- `permission_handler`
- `shared_preferences`
- `video_player`

## Current Features

- Requests gallery permissions on startup
- Loads photos and videos from the device gallery
- Filters out already reviewed media using local persistence
- Lets users swipe left to mark media for deletion
- Lets users swipe right to keep and continue
- Supports album browsing and a large-file review mode
- Calculates estimated space to free before permanent deletion
- Shows a dedicated stats screen with lifetime counters
- Opens media in a full viewer with image zoom and video controls
- Remembers the selected app language between launches

## Project Structure

For this MVP, most of the implementation lives in:

- `lib/main.dart`

Assets used by the project live in:

- `assets/`

## Getting Started

### Requirements

- Flutter 3.x
- Android Studio or Xcode
- A real Android or iOS device is recommended because gallery APIs do not work well on desktop

### Install dependencies

```bash
flutter pub get
```

### Run the app

```bash
flutter run
```

### Run analysis and tests

```bash
dart analyze lib/main.dart test/widget_test.dart
flutter test --no-pub -r compact test/widget_test.dart
```

## Launcher Icon

The launcher icon is generated from:

- `assets/icon.png`

Android adaptive icons also use:

- `assets/icon_foreground.png`

If you update the icon assets, regenerate them with:

```bash
dart run flutter_launcher_icons
```

## Permissions

The app needs access to the gallery to load and manage media.

- Android permissions are configured in `android/app/src/main/AndroidManifest.xml`
- iOS permissions are configured in `ios/Runner/Info.plist`

## Notes

- Permanent deletion behavior may vary by Android version and OEM.
- Some devices may move media to the system trash instead of deleting immediately.
- Video playback depends on device codec support.

## Roadmap Ideas

- Undo last swipe
- Smart duplicate detection
- Favorites and protected media
- Better onboarding
- More granular review filters

## License

Private project for now.
