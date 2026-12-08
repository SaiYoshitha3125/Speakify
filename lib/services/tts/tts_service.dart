import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/models/tts_voice.dart';

/// Word-range callback emitted natively by Android onRangeStart / iOS willSpeakRange.
class TtsWordRange {
  const TtsWordRange({
    required this.start,
    required this.end,
    required this.word,
  });

  final int start;
  final int end;
  final String word;
}

/// Deterministic wrapper around the device's native TTS engine
/// (Android TextToSpeech / iOS AVSpeechSynthesizer).
class TtsService {
  TtsService({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;

  final StreamController<void> _chunkStartedController =
      StreamController<void>.broadcast();
  final StreamController<void> _chunkCompletedController =
      StreamController<void>.broadcast();
  final StreamController<TtsWordRange> _wordProgressController =
      StreamController<TtsWordRange>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  bool _initialized = false;
  bool _isSpeaking = false;
  double _speedMultiplier = AppConstants.defaultSpeechSpeed;
  double _pitch = AppConstants.defaultSpeechPitch;
  TtsVoice? _selectedVoice;
  int _engineMaxInputLength = AppConstants.fallbackEngineMaxLength;

  // Monotonic generation counter guards against stale completion/cancel events
  // firing asynchronously after stop() or a rapid next/previous skip.
  int _speakGeneration = 0;

  Stream<void> get onChunkStarted => _chunkStartedController.stream;
  Stream<void> get onChunkCompleted => _chunkCompletedController.stream;
  Stream<TtsWordRange> get onWordProgress => _wordProgressController.stream;
  Stream<String> get onError => _errorController.stream;

  /// Safe character cap for a single utterance sent to [speakChunk].
  int get safeChunkMaxLength =>
      math.min(_engineMaxInputLength, AppConstants.preferredMaxChunkLength);

  /// Raw engine ceiling (with safety margin) used for multi-part audio file synthesis.
  int get engineMaxInputLength => _engineMaxInputLength;

  double get speedMultiplier => _speedMultiplier;
  double get pitch => _pitch;
  TtsVoice? get selectedVoice => _selectedVoice;

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      await _tts.awaitSpeakCompletion(false);

      if (Platform.isIOS) {
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          <IosTextToSpeechAudioCategoryOptions>[
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.duckOthers,
          ],
          IosTextToSpeechAudioMode.spokenAudio,
        );
      }

      if (Platform.isAndroid) {
        final maxLen = await _tts.getMaxSpeechInputLength;
        if (maxLen != null && maxLen > 100) {
          // Leave a small safety margin below the engine's hard ceiling.
          _engineMaxInputLength = maxLen - 50;
        }
      }

      _registerHandlers();
      await setSpeedMultiplier(_speedMultiplier);
      await setPitch(_pitch);
      _initialized = true;
    } catch (e) {
      throw TtsEngineException(
        'Failed to initialize the device Text-to-Speech engine.',
        cause: e,
      );
    }
  }

  void _registerHandlers() {
    _tts.setStartHandler(() {
      if (!_chunkStartedController.isClosed) {
        _chunkStartedController.add(null);
      }
    });

    _tts.setCompletionHandler(() {
      if (!_chunkCompletedController.isClosed) {
        _chunkCompletedController.add(null);
      }
    });

    _tts.setProgressHandler((String text, int start, int end, String word) {
      if (!_wordProgressController.isClosed) {
        _wordProgressController.add(
          TtsWordRange(start: start, end: end, word: word),
        );
      }
    });

    _tts.setErrorHandler((dynamic message) {
      if (!_errorController.isClosed) {
        _errorController.add(message?.toString() ?? 'Unknown TTS engine error');
      }
    });
  }

  /// Speaks a single chunk. Returns the generation token assigned to this utterance
  /// so callers can ignore stale completions if [stop] was called in between.
  Future<int> speakChunk(String text) async {
    if (!_initialized) {
      await initialize();
    }

    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return _speakGeneration;
    }

    final gen = ++_speakGeneration;
    _isSpeaking = true;

    // Re-bind handlers to this generation so late or duplicate onDone callbacks
    // (common on some OEM Android TTS engines) can never double-advance the queue.
    _tts.setCompletionHandler(() {
      if (!_isSpeaking || gen != _speakGeneration) return;
      _isSpeaking = false;
      if (!_chunkCompletedController.isClosed) {
        _chunkCompletedController.add(null);
      }
    });
    _tts.setProgressHandler((String _, int start, int end, String word) {
      if (!_isSpeaking || gen != _speakGeneration) return;
      if (!_wordProgressController.isClosed) {
        _wordProgressController.add(
          TtsWordRange(start: start, end: end, word: word),
        );
      }
    });
    _tts.setErrorHandler((dynamic message) {
      if (gen != _speakGeneration) return;
      _isSpeaking = false;
      if (!_errorController.isClosed) {
        _errorController.add(message?.toString() ?? 'Unknown TTS engine error');
      }
    });

    final result = await _tts.speak(trimmed);
    if (result != 1) {
      _isSpeaking = false;
      throw const TtsEngineException(
        'The TTS engine rejected the speech request. Check that a voice is installed.',
      );
    }
    return gen;
  }

  /// Stops current speech immediately and invalidates any in-flight utterance callbacks.
  Future<void> stop() async {
    _speakGeneration++;
    _isSpeaking = false;
    if (_initialized) {
      await _tts.stop();
    }
  }

  /// Converts a user-facing speed multiplier (0.5x to 3.0x) to platform TTS scale.
  Future<void> setSpeedMultiplier(double multiplier) async {
    final clamped = multiplier.clamp(
      AppConstants.minSpeechSpeed,
      AppConstants.maxSpeechSpeed,
    );
    _speedMultiplier = clamped;

    // flutter_tts treats 0.5 as normal (1.0x) speed cross-platform:
    // - Android internally multiplies by 2.0, so 0.5 -> 1.0x and 1.5 -> 3.0x.
    // - iOS AVSpeechUtterance uses 0.0..1.0 where 0.5 is default rate.
    final platformRate = Platform.isIOS
        ? (0.5 * clamped).clamp(0.1, 1.0)
        : (0.5 * clamped).clamp(0.25, 1.5);

    await _tts.setSpeechRate(platformRate);
  }

  /// Sets TTS pitch (0.5 to 2.0, where 1.0 is default natural pitch).
  Future<void> setPitch(double pitch) async {
    final clamped = pitch.clamp(
      AppConstants.minSpeechPitch,
      AppConstants.maxSpeechPitch,
    );
    _pitch = clamped;
    await _tts.setPitch(clamped);
  }

  /// Adjusts output volume (0.0 to 1.0), used for audio-focus ducking during
  /// transient navigation prompts and restoring full volume afterward.
  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    if (_initialized) {
      await _tts.setVolume(clamped);
    }
  }

  /// Returns all installed native TTS voices sorted by locale then voice name.
  Future<List<TtsVoice>> getAvailableVoices() async {
    if (!_initialized) {
      await initialize();
    }

    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return const <TtsVoice>[];

      final unique = <TtsVoice>{};
      for (final item in raw) {
        final voice = TtsVoice.tryFromDynamic(item);
        if (voice != null) unique.add(voice);
      }

      final sorted = unique.toList()
        ..sort((a, b) {
          final localeCmp = a.normalizedLocale.compareTo(b.normalizedLocale);
          if (localeCmp != 0) return localeCmp;
          return a.name.compareTo(b.name);
        });
      return sorted;
    } catch (_) {
      return const <TtsVoice>[];
    }
  }

  /// Applies a specific installed voice + its matching locale.
  Future<void> setVoice(TtsVoice voice) async {
    if (!_initialized) {
      await initialize();
    }
    _selectedVoice = voice;
    await _tts.setLanguage(voice.locale);
    await _tts.setVoice(voice.toTtsMap());
  }

  /// Checks whether at least one installed voice supports [languageCode] (e.g. "hi", "es", "ja").
  Future<bool> hasInstalledVoiceForLanguage(String languageCode) async {
    final target = languageCode.toLowerCase().split(RegExp(r'[-_]')).first;
    final voices = await getAvailableVoices();
    if (voices.any((v) => v.languageCode == target)) {
      return true;
    }
    try {
      final dynamic available = await _tts.isLanguageAvailable(languageCode);
      return available == true || available == 1;
    } catch (_) {
      return false;
    }
  }

  /// Fast, zero-dependency script & stop-word heuristic to detect the primary
  /// language of a PDF page so we can warn the user if no matching voice is installed.
  String? detectLanguageHint(String sampleText) {
    final text = sampleText.trim();
    if (text.length < 24) return null;

    var devanagari = 0;
    var arabic = 0;
    var cyrillic = 0;
    var hiraganaKatakana = 0;
    var hangul = 0;
    var cjk = 0;
    var greek = 0;
    var hebrew = 0;
    var latin = 0;

    final maxInspect = math.min(text.length, 600);
    for (var i = 0; i < maxInspect; i++) {
      final cp = text.codeUnitAt(i);
      if (cp >= 0x0900 && cp <= 0x097F) {
        devanagari++;
      } else if (cp >= 0x0600 && cp <= 0x06FF) {
        arabic++;
      } else if (cp >= 0x0400 && cp <= 0x04FF) {
        cyrillic++;
      } else if ((cp >= 0x3040 && cp <= 0x30FF)) {
        hiraganaKatakana++;
      } else if (cp >= 0xAC00 && cp <= 0xD7AF) {
        hangul++;
      } else if (cp >= 0x4E00 && cp <= 0x9FFF) {
        cjk++;
      } else if (cp >= 0x0370 && cp <= 0x03FF) {
        greek++;
      } else if (cp >= 0x0590 && cp <= 0x05FF) {
        hebrew++;
      } else if ((cp >= 0x0041 && cp <= 0x024F)) {
        latin++;
      }
    }

    if (hiraganaKatakana >= 6) return 'ja';
    if (hangul >= 6) return 'ko';
    if (cjk >= 10) return 'zh';
    if (devanagari >= 10) return 'hi';
    if (arabic >= 10) return 'ar';
    if (cyrillic >= 10) return 'ru';
    if (greek >= 10) return 'el';
    if (hebrew >= 10) return 'he';

    if (latin >= 20) {
      final lower = ' ${text.substring(0, maxInspect).toLowerCase()} ';
      if (_countHits(lower, const <String>[' el ', ' la ', ' los ', ' que ', ' para ', ' con ']) >= 3) {
        return 'es';
      }
      if (_countHits(lower, const <String>[' le ', ' la ', ' les ', ' des ', ' une ', ' dans ', ' est ']) >= 3) {
        return 'fr';
      }
      if (_countHits(lower, const <String>[' der ', ' die ', ' das ', ' und ', ' nicht ', ' mit ']) >= 3) {
        return 'de';
      }
      if (_countHits(lower, const <String>[' não ', ' para ', ' uma ', ' com ', ' dos ', ' que ']) >= 3) {
        return 'pt';
      }
      return 'en';
    }

    return null;
  }

  int _countHits(String haystack, List<String> tokens) {
    var hits = 0;
    for (final token in tokens) {
      if (haystack.contains(token)) hits++;
    }
    return hits;
  }

  /// Synthesizes [text] directly to an audio file at [outputFilePath].
  /// Uses Android `TextToSpeech.synthesizeToFile` (.wav) or iOS `AVSpeechSynthesizer.write` (.caf).
  Future<void> synthesizeToFile({
    required String text,
    required String outputFilePath,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const TtsEngineException('Cannot export audio for an empty page.');
    }

    final result = await _tts.synthesizeToFile(trimmed, outputFilePath, true);
    if (result != 1) {
      throw const TtsEngineException(
        'The TTS engine could not synthesize this text to an audio file.',
      );
    }
  }

  Future<void> dispose() async {
    await stop();
    await _chunkStartedController.close();
    await _chunkCompletedController.close();
    await _wordProgressController.close();
    await _errorController.close();
  }
}
