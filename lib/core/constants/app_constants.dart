/// Application-wide constants shared across services, platform channels, and UI.
abstract final class AppConstants {
  // Native platform channel names (must match MainActivity.kt and AppDelegate.swift)
  static const String pdfIntentMethodChannel = 'com.speakify.app/pdf_intent';
  static const String pdfIntentEventChannel = 'com.speakify.app/pdf_intent_events';
  static const String systemActionsMethodChannel = 'com.speakify.app/system_actions';

  // Android foreground service media notification channel
  static const String audioNotificationChannelId = 'com.speakify.app.channel.audio';
  static const String audioNotificationChannelName = 'Speakify Reading Playback';

  // Volume level used while ducked for transient prompts (e.g. turn-by-turn navigation)
  static const double duckedTtsVolume = 0.25;
  static const double normalTtsVolume = 1.0;

  // Speech rate range requested by product requirements (0.5x to 3.0x)
  static const double minSpeechSpeed = 0.5;
  static const double maxSpeechSpeed = 3.0;
  static const double defaultSpeechSpeed = 1.0;

  static const List<double> speechSpeedPresets = <double>[
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
    3.0,
  ];

  // Speech pitch range supported by native TTS engines
  static const double minSpeechPitch = 0.5;
  static const double maxSpeechPitch = 2.0;
  static const double defaultSpeechPitch = 1.0;

  // Sleep timer quick-select durations in minutes
  static const List<int> sleepTimerPresetMinutes = <int>[5, 10, 15, 30, 45, 60];

  // Safe TTS chunk ceiling. Even if an engine reports 4000+, capping sentence
  // sub-chunks at 800 characters keeps pause/resume and word-tracking snappy.
  static const int preferredMaxChunkLength = 800;
  static const int fallbackEngineMaxLength = 3500;

  // Bounded in-memory page text cache size (current + prev + next) to keep
  // RAM flat even on 1,000+ page PDFs.
  static const int maxCachedPages = 3;
}
