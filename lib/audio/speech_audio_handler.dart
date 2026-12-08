import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:speakify/audio/audio_focus_manager.dart';
import 'package:speakify/audio/sleep_timer_controller.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/models/pdf_document_record.dart';
import 'package:speakify/models/speech_progress.dart';
import 'package:speakify/models/tts_voice.dart';
import 'package:speakify/services/pdf/pdf_service.dart';
import 'package:speakify/services/tts/tts_service.dart';

/// Immutable snapshot emitted by [SpeechAudioHandler] whenever playback, page,
/// OCR status, speed, pitch, voice, sleep timer, or error/info status changes.
class AudioReaderSnapshot {
  const AudioReaderSnapshot({
    this.activeDocument,
    this.currentPage,
    this.progress = const SpeechProgress(),
    this.speechSpeed = AppConstants.defaultSpeechSpeed,
    this.speechPitch = AppConstants.defaultSpeechPitch,
    this.selectedVoice,
    this.missingLanguageCode,
    this.sleepTimer = const SleepTimerState(),
    this.isRunningOcr = false,
    this.errorMessage,
    this.infoMessage,
  });

  final PdfDocumentRecord? activeDocument;
  final PageContent? currentPage;
  final SpeechProgress progress;
  final double speechSpeed;
  final double speechPitch;
  final TtsVoice? selectedVoice;
  final String? missingLanguageCode;
  final SleepTimerState sleepTimer;
  final bool isRunningOcr;
  final String? errorMessage;
  final String? infoMessage;

  bool get isPlaying => progress.status == PlaybackStatus.playing;
  bool get isPaused => progress.status == PlaybackStatus.paused;
  bool get isLoadingPage => progress.status == PlaybackStatus.loadingPage;

  AudioReaderSnapshot copyWith({
    PdfDocumentRecord? activeDocument,
    bool clearActiveDocument = false,
    PageContent? currentPage,
    bool clearCurrentPage = false,
    SpeechProgress? progress,
    double? speechSpeed,
    double? speechPitch,
    TtsVoice? selectedVoice,
    bool clearSelectedVoice = false,
    String? missingLanguageCode,
    bool clearMissingLanguage = false,
    SleepTimerState? sleepTimer,
    bool? isRunningOcr,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return AudioReaderSnapshot(
      activeDocument:
          clearActiveDocument ? null : (activeDocument ?? this.activeDocument),
      currentPage: clearCurrentPage ? null : (currentPage ?? this.currentPage),
      progress: progress ?? this.progress,
      speechSpeed: speechSpeed ?? this.speechSpeed,
      speechPitch: speechPitch ?? this.speechPitch,
      selectedVoice:
          clearSelectedVoice ? null : (selectedVoice ?? this.selectedVoice),
      missingLanguageCode: clearMissingLanguage
          ? null
          : (missingLanguageCode ?? this.missingLanguageCode),
      sleepTimer: sleepTimer ?? this.sleepTimer,
      isRunningOcr: isRunningOcr ?? this.isRunningOcr,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

/// Foreground-service-backed audio handler extending [BaseAudioHandler].
class SpeechAudioHandler extends BaseAudioHandler {
  SpeechAudioHandler({
    required PdfService pdfService,
    required TtsService ttsService,
    required AudioFocusManager audioFocusManager,
    PdfExtractionOptions initialExtractionOptions = const PdfExtractionOptions(),
  })  : _pdf = pdfService,
        _tts = ttsService,
        _focusManager = audioFocusManager,
        _extractionOptions = initialExtractionOptions {
    _sleepTimer = SleepTimerController(
      onExpired: () async {
        await pause();
        _emitSnapshot(
          _snapshot.copyWith(infoMessage: 'Sleep timer ended. Reading paused.'),
        );
      },
    );

    _sleepTimerSub = _sleepTimer.stateStream.listen((timerState) {
      _emitSnapshot(_snapshot.copyWith(sleepTimer: timerState));
    });

    _completeSub = _tts.onChunkCompleted.listen((_) {
      unawaited(_handleChunkCompleted());
    });

    _wordProgressSub = _tts.onWordProgress.listen((range) {
      if (!_snapshot.isPlaying) return;
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(
            wordStart: range.start,
            wordEnd: range.end,
          ),
        ),
      );
    });

    _errorSub = _tts.onError.listen((message) {
      _wasPlayingBeforeInterruption = false;
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(
            status: PlaybackStatus.paused,
            clearWordRange: true,
          ),
          errorMessage: 'Text-to-speech error: $message',
        ),
      );
      _broadcastPlaybackState();
    });

    unawaited(_initAudioFocus());
  }

  final PdfService _pdf;
  final TtsService _tts;
  final AudioFocusManager _focusManager;
  late final SleepTimerController _sleepTimer;

  final StreamController<AudioReaderSnapshot> _snapshotController =
      StreamController<AudioReaderSnapshot>.broadcast();

  StreamSubscription<SleepTimerState>? _sleepTimerSub;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<TtsWordRange>? _wordProgressSub;
  StreamSubscription<String>? _errorSub;

  AudioReaderSnapshot _snapshot = const AudioReaderSnapshot();
  PdfExtractionOptions _extractionOptions;
  bool _wasPlayingBeforeInterruption = false;

  Future<void> Function(PdfDocumentRecord doc, int pageIndex, int chunkIndex)?
      onPositionChanged;
  Future<void> Function(PdfDocumentRecord doc)? onAudioPrefsChanged;

  AudioReaderSnapshot get currentSnapshot => _snapshot;
  Stream<AudioReaderSnapshot> get snapshotStream => _snapshotController.stream;

  Future<void> _initAudioFocus() async {
    await _focusManager.initialize(
      AudioFocusCallbacks(
        onPauseForInterruption: _handleInterruptionPause,
        onResumeAfterInterruption: _handleInterruptionResume,
        onDuckBegin: () => _tts.setVolume(AppConstants.duckedTtsVolume),
        onDuckEnd: () => _tts.setVolume(AppConstants.normalTtsVolume),
        onBecomingNoisy: _handleBecomingNoisy,
      ),
    );
  }

  void clearMessages() {
    _emitSnapshot(_snapshot.copyWith(clearError: true, clearInfo: true));
  }

  /// Updates header/footer stripping, hyphenation repair, or auto-OCR options
  /// and refreshes the currently open page so changes take effect immediately.
  Future<void> updateExtractionOptions(PdfExtractionOptions options) async {
    if (_extractionOptions == options) return;
    _extractionOptions = options;
    _pdf.clearPageCache();

    final doc = _snapshot.activeDocument;
    if (doc != null) {
      final wasPlaying = _snapshot.isPlaying;
      final pageIdx = _snapshot.progress.pageIndex;
      await _tts.stop();
      await _loadPage(pageIdx, initialChunkIndex: 0);
      if (wasPlaying && (_snapshot.currentPage?.chunks.isNotEmpty ?? false)) {
        await play();
      }
    }
  }

  /// Runs on-device ML Kit OCR on the current scanned page and caches it in SQLite.
  Future<void> runOcrOnCurrentPage({bool autoPlay = false}) async {
    final doc = _snapshot.activeDocument;
    if (doc == null) return;
    final pageIdx = _snapshot.progress.pageIndex;

    await _tts.stop();
    _emitSnapshot(
      _snapshot.copyWith(
        isRunningOcr: true,
        clearError: true,
        clearInfo: true,
      ),
    );

    try {
      final page = await _pdf.runOcrOnPage(
        pageIdx,
        maxChunkLength: _tts.safeChunkMaxLength,
        documentId: doc.id,
        options: _extractionOptions,
      );

      _emitSnapshot(
        _snapshot.copyWith(
          isRunningOcr: false,
          currentPage: page,
          progress: SpeechProgress(
            pageIndex: pageIdx,
            chunkIndex: 0,
            status: PlaybackStatus.idle,
          ),
          infoMessage: page.chunks.isEmpty
              ? 'OCR completed, but no readable text was detected on Page ${pageIdx + 1}.'
              : 'Extracted ${page.chunks.length} sentences from scanned Page ${pageIdx + 1}.',
        ),
      );

      _broadcastMediaItem();
      _broadcastPlaybackState();

      if (page.chunks.isNotEmpty) {
        unawaited(_checkPageLanguageVoice(page.rawText));
        if (autoPlay) {
          await play();
        }
      }
    } on AppException catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(isRunningOcr: false, errorMessage: e.message),
      );
    } catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          isRunningOcr: false,
          errorMessage: 'OCR failed: $e',
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Sleep timer controls
  // ---------------------------------------------------------------------------

  void startSleepTimer(Duration duration) => _sleepTimer.startCountdown(duration);
  void setSleepTimerEndOfPage() => _sleepTimer.setStopAtEndOfPage();
  void cancelSleepTimer() => _sleepTimer.cancel();

  // ---------------------------------------------------------------------------
  // Document & playback controls
  // ---------------------------------------------------------------------------

  Future<PdfDocumentRecord> openDocument(
    PdfDocumentRecord record, {
    required PdfPasswordPrompt passwordProvider,
  }) async {
    _wasPlayingBeforeInterruption = false;
    await _tts.stop();
    await _tts.initialize();
    await _tts.setVolume(AppConstants.normalTtsVolume);
    await _tts.setSpeedMultiplier(record.speechSpeed);
    await _tts.setPitch(record.speechPitch);

    final savedVoice = record.selectedVoice;
    if (savedVoice != null) {
      await _tts.setVoice(savedVoice);
    }

    final pageCount = await _pdf.openDocument(
      record.filePath,
      passwordProvider: passwordProvider,
    );

    final updatedRecord = record.copyWith(
      pageCount: pageCount,
      lastOpenedAt: DateTime.now(),
    );

    _emitSnapshot(
      _snapshot.copyWith(
        activeDocument: updatedRecord,
        speechSpeed: updatedRecord.speechSpeed,
        speechPitch: updatedRecord.speechPitch,
        selectedVoice: savedVoice,
        clearSelectedVoice: savedVoice == null,
        clearMissingLanguage: true,
        isRunningOcr: false,
        clearError: true,
        clearInfo: true,
      ),
    );

    final startPage = updatedRecord.lastPageIndex.clamp(0, pageCount - 1);
    await _loadPage(startPage, initialChunkIndex: updatedRecord.lastSentenceIndex);

    return _snapshot.activeDocument ?? updatedRecord;
  }

  Future<void> goToPage(
    int pageIndex, {
    int initialChunkIndex = 0,
    bool autoPlay = false,
  }) async {
    final doc = _snapshot.activeDocument;
    if (doc == null) return;
    final clampedPage = pageIndex.clamp(0, doc.pageCount - 1);

    _wasPlayingBeforeInterruption = false;
    await _tts.stop();
    await _loadPage(clampedPage, initialChunkIndex: initialChunkIndex);

    if (autoPlay) {
      await play();
    }
  }

  Future<void> playFromChunk(int chunkIndex) async {
    final page = _snapshot.currentPage;
    if (page == null || page.isEmpty) return;

    final safeIndex = chunkIndex.clamp(0, page.chunks.length - 1);
    _wasPlayingBeforeInterruption = false;
    await _tts.stop();

    final hasFocus = await _focusManager.requestFocus();
    if (!hasFocus) {
      _emitSnapshot(
        _snapshot.copyWith(
          infoMessage:
              'Cannot start reading while another call or audio source holds focus.',
        ),
      );
      return;
    }

    await _tts.setVolume(AppConstants.normalTtsVolume);
    await _speakChunkAt(safeIndex);
  }

  Future<void> nextPage() async {
    final doc = _snapshot.activeDocument;
    if (doc == null) return;
    final next = _snapshot.progress.pageIndex + 1;
    if (next < doc.pageCount) {
      await goToPage(next, autoPlay: _snapshot.isPlaying);
    }
  }

  Future<void> previousPage() async {
    final prev = _snapshot.progress.pageIndex - 1;
    if (prev >= 0) {
      await goToPage(prev, autoPlay: _snapshot.isPlaying);
    }
  }

  Future<void> setSpeedMultiplier(double multiplier) async {
    final clamped = multiplier.clamp(
      AppConstants.minSpeechSpeed,
      AppConstants.maxSpeechSpeed,
    );
    final wasPlaying = _snapshot.isPlaying;

    await _tts.setSpeedMultiplier(clamped);

    final updatedDoc = _snapshot.activeDocument?.copyWith(speechSpeed: clamped);
    _emitSnapshot(
      _snapshot.copyWith(activeDocument: updatedDoc, speechSpeed: clamped),
    );
    if (updatedDoc != null) {
      unawaited(onAudioPrefsChanged?.call(updatedDoc));
    }
    _broadcastPlaybackState();

    if (wasPlaying) {
      await _tts.stop();
      await _speakChunkAt(_snapshot.progress.chunkIndex);
    }
  }

  Future<void> setPitch(double pitch) async {
    final clamped = pitch.clamp(
      AppConstants.minSpeechPitch,
      AppConstants.maxSpeechPitch,
    );
    final wasPlaying = _snapshot.isPlaying;

    await _tts.setPitch(clamped);

    final updatedDoc = _snapshot.activeDocument?.copyWith(speechPitch: clamped);
    _emitSnapshot(
      _snapshot.copyWith(activeDocument: updatedDoc, speechPitch: clamped),
    );
    if (updatedDoc != null) {
      unawaited(onAudioPrefsChanged?.call(updatedDoc));
    }

    if (wasPlaying) {
      await _tts.stop();
      await _speakChunkAt(_snapshot.progress.chunkIndex);
    }
  }

  Future<void> setVoice(TtsVoice voice) async {
    final wasPlaying = _snapshot.isPlaying;

    await _tts.setVoice(voice);

    final updatedDoc = _snapshot.activeDocument?.copyWith(
      voiceName: voice.name,
      voiceLocale: voice.locale,
    );
    _emitSnapshot(
      _snapshot.copyWith(
        activeDocument: updatedDoc,
        selectedVoice: voice,
        clearMissingLanguage: true,
      ),
    );
    if (updatedDoc != null) {
      unawaited(onAudioPrefsChanged?.call(updatedDoc));
    }

    if (wasPlaying) {
      await _tts.stop();
      await _speakChunkAt(_snapshot.progress.chunkIndex);
    }
  }

  Future<void> recheckMissingVoice() async {
    final page = _snapshot.currentPage;
    if (page == null || page.isEmpty) return;
    await _checkPageLanguageVoice(page.rawText);
  }

  // ---------------------------------------------------------------------------
  // BaseAudioHandler overrides
  // ---------------------------------------------------------------------------

  @override
  Future<void> play() async {
    final page = _snapshot.currentPage;
    if (page == null) return;

    if (page.isEmpty) {
      _emitSnapshot(
        _snapshot.copyWith(
          infoMessage:
              'Page ${page.pageIndex + 1} has no text layer. Tap "Run On-Device OCR" to extract text.',
        ),
      );
      return;
    }

    _wasPlayingBeforeInterruption = false;
    final hasFocus = await _focusManager.requestFocus();
    if (!hasFocus) {
      _emitSnapshot(
        _snapshot.copyWith(
          infoMessage:
              'Cannot start reading while another call or audio source holds focus.',
        ),
      );
      return;
    }

    await _tts.setVolume(AppConstants.normalTtsVolume);
    final chunkIndex =
        _snapshot.progress.chunkIndex.clamp(0, page.chunks.length - 1);
    await _speakChunkAt(chunkIndex);
  }

  @override
  Future<void> pause() async {
    _wasPlayingBeforeInterruption = false;
    await _pauseInternal();
  }

  @override
  Future<void> stop() async {
    _wasPlayingBeforeInterruption = false;
    _sleepTimer.cancel();
    await _tts.stop();
    await _focusManager.abandonFocus();

    final pageIdx = _snapshot.progress.pageIndex;
    _emitSnapshot(
      _snapshot.copyWith(
        progress: SpeechProgress(
          pageIndex: pageIdx,
          chunkIndex: 0,
          status: PlaybackStatus.idle,
        ),
      ),
    );
    _recordPosition(pageIdx, 0);
    _broadcastMediaItem();
    _broadcastPlaybackState(forceIdle: true);

    await super.stop();
  }

  @override
  Future<void> skipToNext() async {
    final doc = _snapshot.activeDocument;
    final page = _snapshot.currentPage;
    if (doc == null || page == null) return;

    final wasPlaying = _snapshot.isPlaying;
    final nextIdx = _snapshot.progress.chunkIndex + 1;

    if (nextIdx < page.chunks.length) {
      await _tts.stop();
      if (wasPlaying) {
        await _speakChunkAt(nextIdx);
      } else {
        _emitSnapshot(
          _snapshot.copyWith(
            progress: _snapshot.progress.copyWith(
              chunkIndex: nextIdx,
              clearWordRange: true,
            ),
          ),
        );
        _recordPosition(page.pageIndex, nextIdx);
        _broadcastMediaItem();
        _broadcastPlaybackState();
      }
      return;
    }

    if (page.pageIndex + 1 < doc.pageCount) {
      await goToPage(page.pageIndex + 1, autoPlay: wasPlaying);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    final doc = _snapshot.activeDocument;
    final page = _snapshot.currentPage;
    if (doc == null || page == null) return;

    final wasPlaying = _snapshot.isPlaying;
    final prevIdx = _snapshot.progress.chunkIndex - 1;

    if (prevIdx >= 0) {
      await _tts.stop();
      if (wasPlaying) {
        await _speakChunkAt(prevIdx);
      } else {
        _emitSnapshot(
          _snapshot.copyWith(
            progress: _snapshot.progress.copyWith(
              chunkIndex: prevIdx,
              clearWordRange: true,
            ),
          ),
        );
        _recordPosition(page.pageIndex, prevIdx);
        _broadcastMediaItem();
        _broadcastPlaybackState();
      }
      return;
    }

    if (page.pageIndex > 0) {
      await _tts.stop();
      await _loadPage(page.pageIndex - 1);
      final prevPage = _snapshot.currentPage;
      if (prevPage != null && prevPage.chunks.isNotEmpty) {
        final lastIdx = prevPage.chunks.length - 1;
        if (wasPlaying) {
          await _speakChunkAt(lastIdx);
        } else {
          _emitSnapshot(
            _snapshot.copyWith(
              progress: _snapshot.progress.copyWith(
                chunkIndex: lastIdx,
                clearWordRange: true,
              ),
            ),
          );
          _recordPosition(prevPage.pageIndex, lastIdx);
          _broadcastMediaItem();
          _broadcastPlaybackState();
        }
      }
    }
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        if (_snapshot.isPlaying) {
          await pause();
        } else {
          await play();
        }
      case MediaButton.next:
        await skipToNext();
      case MediaButton.previous:
        await skipToPrevious();
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    await setSpeedMultiplier(speed);
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _pauseInternal() async {
    if (!_snapshot.isPlaying) return;
    await _tts.stop();
    _emitSnapshot(
      _snapshot.copyWith(
        progress: _snapshot.progress.copyWith(
          status: PlaybackStatus.paused,
          clearWordRange: true,
        ),
      ),
    );
    _recordPosition(_snapshot.progress.pageIndex, _snapshot.progress.chunkIndex);
    _broadcastPlaybackState();
  }

  Future<void> _handleInterruptionPause() async {
    if (_snapshot.isPlaying) {
      _wasPlayingBeforeInterruption = true;
      await _pauseInternal();
    }
  }

  Future<void> _handleInterruptionResume() async {
    if (_wasPlayingBeforeInterruption) {
      _wasPlayingBeforeInterruption = false;
      await play();
    }
  }

  Future<void> _handleBecomingNoisy() async {
    _wasPlayingBeforeInterruption = false;
    await _pauseInternal();
  }

  Future<void> _loadPage(int pageIndex, {int initialChunkIndex = 0}) async {
    _emitSnapshot(
      _snapshot.copyWith(
        clearError: true,
        clearInfo: true,
        progress: _snapshot.progress.copyWith(
          pageIndex: pageIndex,
          chunkIndex: 0,
          clearWordRange: true,
          status: PlaybackStatus.loadingPage,
        ),
      ),
    );
    _broadcastPlaybackState();

    try {
      final page = await _pdf.extractPage(
        pageIndex,
        maxChunkLength: _tts.safeChunkMaxLength,
        documentId: _snapshot.activeDocument?.id,
        options: _extractionOptions,
      );

      final safeChunk = page.chunks.isEmpty
          ? 0
          : initialChunkIndex.clamp(0, page.chunks.length - 1);

      _emitSnapshot(
        _snapshot.copyWith(
          currentPage: page,
          progress: SpeechProgress(
            pageIndex: pageIndex,
            chunkIndex: safeChunk,
            status: PlaybackStatus.idle,
          ),
        ),
      );
      _recordPosition(pageIndex, safeChunk);
      _broadcastMediaItem();
      _broadcastPlaybackState();

      if (page.chunks.isNotEmpty) {
        unawaited(_checkPageLanguageVoice(page.rawText));
      }
    } on AppException catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(status: PlaybackStatus.idle),
          errorMessage: e.message,
        ),
      );
      _broadcastPlaybackState();
    } catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(status: PlaybackStatus.idle),
          errorMessage: 'Could not extract text from page ${pageIndex + 1}: $e',
        ),
      );
      _broadcastPlaybackState();
    }
  }

  Future<void> _checkPageLanguageVoice(String rawText) async {
    final hint = _tts.detectLanguageHint(rawText);
    if (hint == null) return;

    final available = await _tts.hasInstalledVoiceForLanguage(hint);
    if (!available) {
      _emitSnapshot(_snapshot.copyWith(missingLanguageCode: hint));
    } else if (_snapshot.missingLanguageCode == hint) {
      _emitSnapshot(_snapshot.copyWith(clearMissingLanguage: true));
    }
  }

  Future<void> _speakChunkAt(int chunkIndex) async {
    final page = _snapshot.currentPage;
    if (page == null || chunkIndex < 0 || chunkIndex >= page.chunks.length) {
      return;
    }

    _emitSnapshot(
      _snapshot.copyWith(
        clearError: true,
        clearInfo: true,
        progress: SpeechProgress(
          pageIndex: page.pageIndex,
          chunkIndex: chunkIndex,
          status: PlaybackStatus.playing,
        ),
      ),
    );
    _recordPosition(page.pageIndex, chunkIndex);
    _broadcastMediaItem();
    _broadcastPlaybackState();

    try {
      await _tts.speakChunk(page.chunks[chunkIndex].text);
    } on AppException catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(status: PlaybackStatus.paused),
          errorMessage: e.message,
        ),
      );
      _broadcastPlaybackState();
    } catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          progress: _snapshot.progress.copyWith(status: PlaybackStatus.paused),
          errorMessage: 'Failed to speak text: $e',
        ),
      );
      _broadcastPlaybackState();
    }
  }

  Future<void> _handleChunkCompleted() async {
    if (!_snapshot.isPlaying) return;

    final doc = _snapshot.activeDocument;
    final page = _snapshot.currentPage;
    if (doc == null || page == null) return;

    final nextChunk = _snapshot.progress.chunkIndex + 1;
    if (nextChunk < page.chunks.length) {
      await _speakChunkAt(nextChunk);
      return;
    }

    if (_sleepTimer.consumeEndOfPageStopIfActive()) {
      await _pauseInternal();
      _emitSnapshot(
        _snapshot.copyWith(
          infoMessage: 'Sleep timer paused at end of page ${page.pageIndex + 1}.',
        ),
      );
      return;
    }

    var candidatePage = page.pageIndex + 1;
    while (candidatePage < doc.pageCount) {
      await _loadPage(candidatePage);
      final loaded = _snapshot.currentPage;
      if (loaded != null && loaded.chunks.isNotEmpty) {
        await _speakChunkAt(0);
        return;
      }
      candidatePage++;
    }

    _sleepTimer.cancel();
    await _focusManager.abandonFocus();
    _emitSnapshot(
      _snapshot.copyWith(
        progress: _snapshot.progress.copyWith(
          status: PlaybackStatus.completed,
          clearWordRange: true,
        ),
        infoMessage: 'Finished reading document.',
      ),
    );
    _broadcastPlaybackState();
  }

  void _recordPosition(int pageIndex, int chunkIndex) {
    final doc = _snapshot.activeDocument;
    if (doc == null) return;
    final updated = doc.copyWith(
      lastPageIndex: pageIndex,
      lastSentenceIndex: chunkIndex,
      lastOpenedAt: DateTime.now(),
    );
    _emitSnapshot(_snapshot.copyWith(activeDocument: updated));
    unawaited(onPositionChanged?.call(updated, pageIndex, chunkIndex));
  }

  void _broadcastMediaItem() {
    final doc = _snapshot.activeDocument;
    if (doc == null) return;

    final pageIdx = _snapshot.progress.pageIndex;
    final chunkIdx = _snapshot.progress.chunkIndex;
    final page = _snapshot.currentPage;

    String subtitle = 'Page ${pageIdx + 1} of ${doc.pageCount}';
    if (page != null && chunkIdx >= 0 && chunkIdx < page.chunks.length) {
      final raw = page.chunks[chunkIdx].text;
      subtitle = raw.length > 90 ? '${raw.substring(0, 87)}…' : raw;
    }

    mediaItem.add(
      MediaItem(
        id: '${doc.id}:$pageIdx:$chunkIdx',
        title: doc.title,
        album: 'Page ${pageIdx + 1} of ${doc.pageCount}',
        artist: subtitle,
        duration: Duration(seconds: doc.pageCount),
      ),
    );
  }

  void _broadcastPlaybackState({bool forceIdle = false}) {
    final isPlaying = _snapshot.isPlaying;
    final doc = _snapshot.activeDocument;

    final processingState = forceIdle
        ? AudioProcessingState.idle
        : switch (_snapshot.progress.status) {
            PlaybackStatus.loadingPage => AudioProcessingState.loading,
            PlaybackStatus.playing => AudioProcessingState.ready,
            PlaybackStatus.paused => AudioProcessingState.ready,
            PlaybackStatus.completed => AudioProcessingState.completed,
            PlaybackStatus.idle =>
              doc != null ? AudioProcessingState.ready : AudioProcessingState.idle,
          };

    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          if (isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const <MediaAction>{
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.stop,
        },
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: processingState,
        playing: isPlaying,
        updatePosition: Duration(seconds: _snapshot.progress.pageIndex + 1),
        speed: _snapshot.speechSpeed,
      ),
    );
  }

  void _emitSnapshot(AudioReaderSnapshot next) {
    _snapshot = next;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(next);
    }
  }

  Future<void> disposeHandler() async {
    await _sleepTimerSub?.cancel();
    await _completeSub?.cancel();
    await _wordProgressSub?.cancel();
    await _errorSub?.cancel();
    await _sleepTimer.dispose();
    await _focusManager.dispose();
    await _tts.dispose();
    await _pdf.dispose();
    await _snapshotController.close();
  }
}
