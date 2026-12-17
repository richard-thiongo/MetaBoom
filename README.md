# MetaBoom

![Flutter](https://img.shields.io/badge/Flutter-3.44.5-02569B?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.12.2-0175C2?style=flat-square&logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-SDK%2024%2B-3DDC84?style=flat-square&logo=android&logoColor=black)
![Kotlin](https://img.shields.io/badge/Kotlin-Native%20Channel-7F52FF?style=flat-square&logo=kotlin&logoColor=white)
![ExifInterface](https://img.shields.io/badge/AndroidX-ExifInterface%201.3.7-FF1600?style=flat-square)
![MediaMetadataRetriever](https://img.shields.io/badge/Media-Retriever%20%26%20Extractor-1F2328?style=flat-square)

**MetaBoom** is an offline-first Android mobile application built with Flutter and native Kotlin that scans photos and videos, extracts embedded container, camera, optic, stream, XMP, and GPS metadata into a structured dictionary, and presents every field in a clean human-readable view.

---

## Features

- **On-Device Photo & Video Scanning**: Inspects local images and videos directly on Android without uploading files to any server.
- **Deep Metadata Extraction**:
  - **Photos**: EXIF tags (`ExifInterface` + pure-Dart `exif`), XMP XML packets, PNG `tEXt` / `zTXt` / `iTXt` chunks, JPEG `COM` comments, bitmap dimensions, color space, and GPS coordinates.
  - **Videos**: `MediaMetadataRetriever` metadata, `MediaExtractor` per-track video/audio stream properties, and MP4/MOV container atom parsing (`moov`, `udta`, `meta`, `keys`, `ilst`).
- **Human-Readable Dictionary**:
  - Formats dates in full (`November 4 2034`).
  - Decodes EXIF and media numeric codes (orientation, flash bitmask, white balance, metering mode, exposure program, color standard/transfer/range, codecs, bitrates, and ISO 6709 GPS coordinates) into plain English.
- **Minimal Dark Glassmorphic Experience**:
  - Black splash screen featuring the `MB` logo followed by `METABOOM`.
  - Dark-overlaid background (`assets/images/main_bg.png`) with two standalone glassmorphic `VIDEO` and `PHOTO` buttons.
  - Centered media preview with a `#FF1600` laser scan animation during extraction.
  - Expanding full-black circular reveal transitioning into self-typing white `SpaceGrotesk` metadata output with one-tap JSON clipboard copy.

---

## Tech Stack

| Layer | Technology | Purpose |
| --- | --- | --- |
| UI Framework | Flutter (`3.44.5`) / Dart (`^3.12.2`) | Dark UI, glassmorphism (`BackdropFilter`), animations |
| Native Bridge | Kotlin (`MethodChannel`) | Off-UI-thread Android media metadata extraction |
| Photo Parsing | `androidx.exifinterface:1.3.7`, `exif: ^3.3.0` | EXIF, XMP, PNG chunks, JPEG comments, GPS tags |
| Video Parsing | `MediaMetadataRetriever`, `MediaExtractor`, MP4 Atom Parser | Video/audio codecs, bitrate, FPS, container atoms |
| Media Picking & Preview | `file_picker: ^13.6.3`, `video_player: ^2.14.1` | Picking local photos/videos and rendering previews |
| Typography | `SpaceGrotesk` (bundled) | Unified UI and animated result typography |

---

## Project Structure

```text
MetaBoom/
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml                       # Android media & location permissions
│       ├── kotlin/com/metaboom/metaboom/
│       │   └── MainActivity.kt                       # Native MethodChannel metadata extractor
│       └── res/
│           ├── drawable/launch_background.xml        # Black native launch background
│           ├── drawable-v21/launch_background.xml
│           └── mipmap-*/ic_launcher.png              # Black-background MB launcher icons
├── assets/
│   ├── fonts/
│   │   └── SpaceGrotesk.ttf                          # Bundled app & result font
│   └── images/
│       ├── logo_mb.png                               # MB brand logo
│       └── main_bg.png                               # Main background image
├── favicon_io/                                       # Source favicon assets
├── lib/
│   ├── main.dart                                     # App entry & dark theme configuration
│   ├── screens/
│   │   ├── splash_screen.dart                        # Black splash screen with MB logo & title
│   │   └── scanner_screen.dart                       # Main glass UI, centered scan & circle reveal
│   ├── services/
│   │   └── metadata_service.dart                     # Channel client, PNG/JPEG/EXIF merge & formatting
│   └── widgets/
│       ├── media_scanner_box.dart                    # Centered media preview + #FF1600 laser scan
│       └── terminal_result.dart                      # Self-typing white result output & copy action
├── test/
│   └── widget_test.dart                              # Formatting, date & widget rendering tests
├── .gitignore
├── pubspec.yaml
└── README.md
```

---

## Prerequisites

- **Flutter SDK** `3.44.5` (Dart `3.12.2`)
- **Java JDK** `17`
- **Android SDK** (`minSdk 24`, `compileSdk` / `targetSdk` managed by Flutter Gradle plugin)
- An Android phone (with USB debugging enabled) or Android emulator

---

## Getting Started

1. **Install dependencies**:

   ```bash
   flutter pub get
   ```

2. **Point Flutter to your Android SDK** (if `ANDROID_HOME` is not set globally on Windows PowerShell):

   ```powershell
   flutter config --android-sdk "$env:LOCALAPPDATA\Android\Sdk"
   ```

3. **Verify connected Android device**:

   ```bash
   flutter devices
   ```

4. **Run in debug mode on your phone**:

   ```bash
   flutter run -d <device-id>
   ```

---

## Testing & Building

Run static analysis, unit/widget tests, and build a debug APK:

```bash
flutter analyze
flutter test
flutter build apk --debug
```

The generated debug APK will be written to:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

---

## Android Permissions

Declared in `android/app/src/main/AndroidManifest.xml`:

- `android.permission.READ_MEDIA_IMAGES` (Android 13+)
- `android.permission.READ_MEDIA_VIDEO` (Android 13+)
- `android.permission.ACCESS_MEDIA_LOCATION` (Preserves embedded GPS location tags on Android 10+)
- `android.permission.READ_EXTERNAL_STORAGE` (`maxSdkVersion="32"` for Android 12 and below)

---

## Notes on Sent vs. Local Photos

- **Local camera photos** keep their original EXIF, XMP, camera, exposure, and GPS headers, so MetaBoom displays detailed capture metadata.
- **Photos received via messaging/social apps** (such as WhatsApp, Instagram, Messenger, or MMS) are typically re-encoded and stripped of EXIF/GPS tags before delivery, leaving only basic file, format, and dimension fields unless shared as an uncompressed document/file.
