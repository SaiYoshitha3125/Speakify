import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/app_settings.dart';
import 'package:speakify/models/tts_voice.dart';
import 'package:speakify/services/storage/settings_repository.dart';
import 'package:speakify/services/tts/tts_service.dart';
import 'package:speakify/state/providers.dart';

class SettingsState {
  const SettingsState({
    required this.settings,
    this.availableVoices = const <TtsVoice>[],
    this.isLoadingVoices = false,
  });

  final AppSettings settings;
  final List<TtsVoice> availableVoices;
  final bool isLoadingVoices;

  SettingsState copyWith({
    AppSettings? settings,
    List<TtsVoice>? availableVoices,
    bool? isLoadingVoices,
  }) {
    return SettingsState(
      settings: settings ?? this.settings,
      availableVoices: availableVoices ?? this.availableVoices,
      isLoadingVoices: isLoadingVoices ?? this.isLoadingVoices,
    );
  }
}

/// Manages global preferences (Dark Mode, defaults, text-pipeline toggles) and
/// the list of installed device TTS voices.
class SettingsNotifier extends Notifier<SettingsState> {
  SettingsRepository get _repo => ref.read(settingsRepositoryProvider);
  TtsService get _tts => ref.read(ttsServiceProvider);

  @override
  SettingsState build() {
    final loaded = _repo.load();
    unawaited(Future<void>.microtask(refreshVoices));
    return SettingsState(settings: loaded, isLoadingVoices: true);
  }

  Future<void> refreshVoices() async {
    state = state.copyWith(isLoadingVoices: true);
    final voices = await _tts.getAvailableVoices();
    state = state.copyWith(
      availableVoices: voices,
      isLoadingVoices: false,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _updateSettings(state.settings.copyWith(themeMode: mode));
  }

  Future<void> cycleThemeMode() async {
    final next = switch (state.settings.themeMode) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    };
    await setThemeMode(next);
  }

  Future<void> setDefaultSpeed(double speed) async {
    await _updateSettings(state.settings.copyWith(defaultSpeed: speed));
  }

  Future<void> setDefaultPitch(double pitch) async {
    await _updateSettings(state.settings.copyWith(defaultPitch: pitch));
  }

  Future<void> setDefaultVoice(TtsVoice? voice) async {
    if (voice == null) {
      await _updateSettings(state.settings.copyWith(clearDefaultVoice: true));
    } else {
      await _updateSettings(
        state.settings.copyWith(
          defaultVoiceName: voice.name,
          defaultVoiceLocale: voice.locale,
        ),
      );
    }
  }

  Future<void> setSkipHeadersFooters(bool enabled) async {
    await _updateSettings(state.settings.copyWith(skipHeadersFooters: enabled));
  }

  Future<void> setFixHyphenation(bool enabled) async {
    await _updateSettings(state.settings.copyWith(fixHyphenation: enabled));
  }

  Future<void> setAutoOcrScannedPages(bool enabled) async {
    await _updateSettings(
      state.settings.copyWith(autoOcrScannedPages: enabled),
    );
  }

  Future<void> _updateSettings(AppSettings next) async {
    state = state.copyWith(settings: next);
    await _repo.save(next);
  }
}
