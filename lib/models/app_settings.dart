import 'package:flutter/material.dart';
import 'package:speakify/core/constants/app_constants.dart';

/// Persisted app-wide preferences stored in SharedPreferences.
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.defaultSpeed = AppConstants.defaultSpeechSpeed,
    this.defaultPitch = AppConstants.defaultSpeechPitch,
    this.defaultVoiceName,
    this.defaultVoiceLocale,
    this.skipHeadersFooters = false,
    this.fixHyphenation = true,
    this.autoOcrScannedPages = false,
  });

  final ThemeMode themeMode;
  final double defaultSpeed;
  final double defaultPitch;
  final String? defaultVoiceName;
  final String? defaultVoiceLocale;

  // Phase 4 text-pipeline preferences stored in the same schema from Phase 3 onward.
  final bool skipHeadersFooters;
  final bool fixHyphenation;
  final bool autoOcrScannedPages;

  AppSettings copyWith({
    ThemeMode? themeMode,
    double? defaultSpeed,
    double? defaultPitch,
    String? defaultVoiceName,
    String? defaultVoiceLocale,
    bool clearDefaultVoice = false,
    bool? skipHeadersFooters,
    bool? fixHyphenation,
    bool? autoOcrScannedPages,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultSpeed: defaultSpeed ?? this.defaultSpeed,
      defaultPitch: defaultPitch ?? this.defaultPitch,
      defaultVoiceName: clearDefaultVoice
          ? null
          : (defaultVoiceName ?? this.defaultVoiceName),
      defaultVoiceLocale: clearDefaultVoice
          ? null
          : (defaultVoiceLocale ?? this.defaultVoiceLocale),
      skipHeadersFooters: skipHeadersFooters ?? this.skipHeadersFooters,
      fixHyphenation: fixHyphenation ?? this.fixHyphenation,
      autoOcrScannedPages: autoOcrScannedPages ?? this.autoOcrScannedPages,
    );
  }
}
