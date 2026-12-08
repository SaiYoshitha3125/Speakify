import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/models/app_settings.dart';

/// Persists global user preferences (theme mode, defaults, text pipeline flags).
class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  static const String _keyThemeMode = 'settings_theme_mode';
  static const String _keyDefaultSpeed = 'settings_default_speed';
  static const String _keyDefaultPitch = 'settings_default_pitch';
  static const String _keyDefaultVoiceName = 'settings_default_voice_name';
  static const String _keyDefaultVoiceLocale = 'settings_default_voice_locale';
  static const String _keySkipHeadersFooters = 'settings_skip_headers_footers';
  static const String _keyFixHyphenation = 'settings_fix_hyphenation';
  static const String _keyAutoOcr = 'settings_auto_ocr';

  AppSettings load() {
    final themeIndex = _prefs.getInt(_keyThemeMode);
    final themeMode = (themeIndex != null &&
            themeIndex >= 0 &&
            themeIndex < ThemeMode.values.length)
        ? ThemeMode.values[themeIndex]
        : ThemeMode.system;

    return AppSettings(
      themeMode: themeMode,
      defaultSpeed:
          _prefs.getDouble(_keyDefaultSpeed) ?? AppConstants.defaultSpeechSpeed,
      defaultPitch:
          _prefs.getDouble(_keyDefaultPitch) ?? AppConstants.defaultSpeechPitch,
      defaultVoiceName: _prefs.getString(_keyDefaultVoiceName),
      defaultVoiceLocale: _prefs.getString(_keyDefaultVoiceLocale),
      skipHeadersFooters: _prefs.getBool(_keySkipHeadersFooters) ?? false,
      fixHyphenation: _prefs.getBool(_keyFixHyphenation) ?? true,
      autoOcrScannedPages: _prefs.getBool(_keyAutoOcr) ?? false,
    );
  }

  Future<void> save(AppSettings settings) async {
    await _prefs.setInt(_keyThemeMode, settings.themeMode.index);
    await _prefs.setDouble(_keyDefaultSpeed, settings.defaultSpeed);
    await _prefs.setDouble(_keyDefaultPitch, settings.defaultPitch);

    if (settings.defaultVoiceName != null &&
        settings.defaultVoiceLocale != null) {
      await _prefs.setString(_keyDefaultVoiceName, settings.defaultVoiceName!);
      await _prefs.setString(
        _keyDefaultVoiceLocale,
        settings.defaultVoiceLocale!,
      );
    } else {
      await _prefs.remove(_keyDefaultVoiceName);
      await _prefs.remove(_keyDefaultVoiceLocale);
    }

    await _prefs.setBool(_keySkipHeadersFooters, settings.skipHeadersFooters);
    await _prefs.setBool(_keyFixHyphenation, settings.fixHyphenation);
    await _prefs.setBool(_keyAutoOcr, settings.autoOcrScannedPages);
  }
}
