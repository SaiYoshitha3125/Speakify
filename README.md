# Speakify

A Flutter mobile app (Android-first, iOS-ready) that reads PDFs aloud using native on-device Text-to-Speech.

## Features
- **Open PDFs from anywhere:** in-app file picker (Android SAF / iOS Document Picker), Android **Open with** (`ACTION_VIEW`), Android **Share** (`ACTION_SEND` from WhatsApp, Gmail, Drive), iOS **Open in**, and a persistent **Recent documents** list.
- **Lazy page-by-page extraction:** powered by `pdfrx` (PDFium) with a bounded 3-page LRU cache so large 300+ page PDFs open fast and stay low-memory.
- **Background playback & system integration:** Android foreground service (`mediaPlayback`), media-style notification & lock-screen controls, Bluetooth/wired headset button support, audio focus handling (phone calls, ducking, headphone unplug), and OEM battery-optimization guidance.
- **Synced reading experience:** word- and sentence-level highlighting synced to native TTS progress callbacks, smooth auto-scroll with manual-scroll override, tap-any-sentence-to-play, page `X of Y` seek bar, speed (`0.5x`–`3.0x`), pitch (`0.5x`–`2.0x`), installed voice/language picker with missing-voice installer guidance, sleep timer, and Light/Dark/System theme modes.
- **Offline intelligence & polish:** on-device Google ML Kit OCR fallback (cached per page in SQLite), multi-column reading-order reconstruction, toggleable header/footer skipping and hyphenation repair, per-document bookmarks, kill/restart position recovery ("Resume where you left off"), and offline page audio export (`.wav`/`.caf`).

## Getting Started

```bash
flutter pub get
flutter test
flutter run
```

## Architecture
- `lib/presentation/` — Material 3 screens & widgets
- `lib/state/` — Riverpod notifiers (`ReaderNotifier`, `LibraryNotifier`, `SettingsNotifier`, `BookmarksNotifier`)
- `lib/audio/` — `SpeechAudioHandler` (`audio_service`), `AudioFocusManager` (`audio_session`), `SleepTimerController`
- `lib/services/pdf/` — `PdfService` (`pdfrx`), `LayoutAnalyzer`, `TextCleaner`, `SentenceChunker`, `OcrService` (`google_mlkit_text_recognition`)
- `lib/services/tts/` — `TtsService` (`flutter_tts`), `AudioExportService`
- `lib/services/storage/` — `AppDatabase` (`sqflite`), `DocumentImporter`, `SettingsRepository`
- `lib/services/platform/` — native Android (`MainActivity.kt`, `PdfIntentHandler.kt`, `SystemActionsHandler.kt`) and iOS (`AppDelegate.swift`) bridges
