import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/audio/sleep_timer_controller.dart';
import 'package:speakify/audio/speech_audio_handler.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/models/bookmark.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/models/pdf_document_record.dart';
import 'package:speakify/models/speech_progress.dart';
import 'package:speakify/models/tts_voice.dart';
import 'package:speakify/services/pdf/pdf_service.dart';
import 'package:speakify/services/platform/pdf_intent_service.dart';
import 'package:speakify/services/platform/system_actions_service.dart';
import 'package:speakify/services/storage/app_database.dart';
import 'package:speakify/services/storage/document_importer.dart';
import 'package:speakify/services/tts/audio_export_service.dart';
import 'package:speakify/state/providers.dart';

/// Immutable UI state synchronized with [SpeechAudioHandler].
class ReaderState {
  const ReaderState({
    this.activeDocument,
    this.currentPage,
    this.progress = const SpeechProgress(),
    this.speechSpeed = AppConstants.defaultSpeechSpeed,
    this.speechPitch = AppConstants.defaultSpeechPitch,
    this.selectedVoice,
    this.missingLanguageCode,
    this.sleepTimer = const SleepTimerState(),
    this.isOpeningDocument = false,
    this.isRunningOcr = false,
    this.isExportingAudio = false,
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
  final bool isOpeningDocument;
  final bool isRunningOcr;
  final bool isExportingAudio;
  final String? errorMessage;
  final String? infoMessage;

  bool get isPlaying => progress.status == PlaybackStatus.playing;
  bool get isPaused => progress.status == PlaybackStatus.paused;
  bool get isLoadingPage => progress.status == PlaybackStatus.loadingPage;

  ReaderState copyWith({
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
    bool? isOpeningDocument,
    bool? isRunningOcr,
    bool? isExportingAudio,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return ReaderState(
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
      isOpeningDocument: isOpeningDocument ?? this.isOpeningDocument,
      isRunningOcr: isRunningOcr ?? this.isRunningOcr,
      isExportingAudio: isExportingAudio ?? this.isExportingAudio,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

/// Coordinates PDF imports, OCR fallback, bookmarks, audio export, SQLite
/// recovery, and live streams from [SpeechAudioHandler].
class ReaderNotifier extends Notifier<ReaderState> {
  StreamSubscription<AudioReaderSnapshot>? _snapshotSub;
  bool _hasRequestedNotificationPerm = false;

  SpeechAudioHandler get _handler => ref.read(audioHandlerProvider);
  DocumentImporter get _importer => ref.read(documentImporterProvider);
  AppDatabase get _db => ref.read(appDatabaseProvider);
  AudioExportService get _audioExporter => ref.read(audioExportServiceProvider);
  SystemActionsService get _systemActions =>
      ref.read(systemActionsServiceProvider);

  @override
  ReaderState build() {
    unawaited(_snapshotSub?.cancel());

    _snapshotSub = _handler.snapshotStream.listen(_applySnapshot);
    ref.onDispose(() {
      unawaited(_snapshotSub?.cancel());
    });

    final initial = _handler.currentSnapshot;
    return ReaderState(
      activeDocument: initial.activeDocument,
      currentPage: initial.currentPage,
      progress: initial.progress,
      speechSpeed: initial.speechSpeed,
      speechPitch: initial.speechPitch,
      selectedVoice: initial.selectedVoice,
      missingLanguageCode: initial.missingLanguageCode,
      sleepTimer: initial.sleepTimer,
      isRunningOcr: initial.isRunningOcr,
      errorMessage: initial.errorMessage,
      infoMessage: initial.infoMessage,
    );
  }

  void _applySnapshot(AudioReaderSnapshot snapshot) {
    final active = snapshot.activeDocument;
    if (active != null) {
      ref.read(libraryProvider.notifier).updateInMemory(active);
    }

    state = state.copyWith(
      activeDocument: active,
      clearActiveDocument: active == null,
      currentPage: snapshot.currentPage,
      clearCurrentPage: snapshot.currentPage == null,
      progress: snapshot.progress,
      speechSpeed: snapshot.speechSpeed,
      speechPitch: snapshot.speechPitch,
      selectedVoice: snapshot.selectedVoice,
      clearSelectedVoice: snapshot.selectedVoice == null,
      missingLanguageCode: snapshot.missingLanguageCode,
      clearMissingLanguage: snapshot.missingLanguageCode == null,
      sleepTimer: snapshot.sleepTimer,
      isRunningOcr: snapshot.isRunningOcr,
      errorMessage: snapshot.errorMessage,
      clearError: snapshot.errorMessage == null,
      infoMessage: snapshot.infoMessage,
      clearInfo: snapshot.infoMessage == null,
    );
  }

  void clearMessages() {
    _handler.clearMessages();
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<bool> pickAndOpenPdf({
    required PdfPasswordPrompt passwordProvider,
  }) async {
    state = state.copyWith(
      isOpeningDocument: true,
      clearError: true,
      clearInfo: true,
    );
    try {
      final imported = await _importer.pickPdfFromDevice();
      if (imported == null) {
        state = state.copyWith(isOpeningDocument: false);
        return false;
      }
      return await _openImportedFile(imported, passwordProvider: passwordProvider);
    } on AppException catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: e.message,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: 'Unexpected error picking PDF: $e',
      );
      return false;
    }
  }

  Future<bool> openIncomingIntent(
    IncomingPdfIntent incoming, {
    required PdfPasswordPrompt passwordProvider,
  }) async {
    state = state.copyWith(
      isOpeningDocument: true,
      clearError: true,
      clearInfo: true,
    );
    try {
      final imported = await _importer.importFromPath(
        incoming.stagedFilePath,
        displayName: incoming.displayName,
        deleteSourceAfterCopy: true,
      );
      return await _openImportedFile(imported, passwordProvider: passwordProvider);
    } on AppException catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: e.message,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: 'Failed to open shared PDF: $e',
      );
      return false;
    }
  }

  Future<bool> openRecord(
    PdfDocumentRecord record, {
    required PdfPasswordPrompt passwordProvider,
    bool autoPlay = false,
  }) async {
    state = state.copyWith(
      isOpeningDocument: true,
      clearError: true,
      clearInfo: true,
    );
    try {
      final updated = await _handler.openDocument(
        record,
        passwordProvider: passwordProvider,
      );
      await ref.read(libraryProvider.notifier).upsertDocument(updated);
      state = state.copyWith(isOpeningDocument: false);
      if (autoPlay) {
        await play();
      }
      return true;
    } on AppException catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: e.message,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isOpeningDocument: false,
        errorMessage: 'Failed to open PDF: $e',
      );
      return false;
    }
  }

  Future<bool> _openImportedFile(
    ImportedPdfFile imported, {
    required PdfPasswordPrompt passwordProvider,
  }) async {
    final persisted = await _db.getDocumentById(imported.contentHash);
    final defaults = ref.read(settingsProvider).settings;

    final record = persisted?.copyWith(
          title: imported.displayTitle,
          filePath: imported.privatePath,
          lastOpenedAt: DateTime.now(),
        ) ??
        PdfDocumentRecord(
          id: imported.contentHash,
          title: imported.displayTitle,
          filePath: imported.privatePath,
          pageCount: 1,
          speechSpeed: defaults.defaultSpeed,
          speechPitch: defaults.defaultPitch,
          voiceName: defaults.defaultVoiceName,
          voiceLocale: defaults.defaultVoiceLocale,
          lastOpenedAt: DateTime.now(),
        );

    final updated = await _handler.openDocument(
      record,
      passwordProvider: passwordProvider,
    );
    await ref.read(libraryProvider.notifier).upsertDocument(updated);
    state = state.copyWith(isOpeningDocument: false);
    return true;
  }

  Future<void> _ensureNotificationPermissionOnce() async {
    if (_hasRequestedNotificationPerm) return;
    _hasRequestedNotificationPerm = true;
    await _systemActions.requestNotificationPermission();
  }

  Future<void> goToPage(
    int pageIndex, {
    int initialChunkIndex = 0,
    bool autoPlay = false,
  }) async {
    if (autoPlay) {
      await _ensureNotificationPermissionOnce();
    }
    await _handler.goToPage(
      pageIndex,
      initialChunkIndex: initialChunkIndex,
      autoPlay: autoPlay,
    );
  }

  Future<void> jumpToBookmark(Bookmark bookmark) async {
    await goToPage(
      bookmark.pageIndex,
      initialChunkIndex: bookmark.sentenceIndex,
      autoPlay: state.isPlaying,
    );
  }

  Future<void> runOcrOnCurrentPage({bool autoPlay = false}) async {
    if (autoPlay) {
      await _ensureNotificationPermissionOnce();
    }
    await _handler.runOcrOnCurrentPage(autoPlay: autoPlay);
  }

  Future<void> updateTextPipelineOptions({
    bool? skipHeadersFooters,
    bool? fixHyphenation,
    bool? autoOcrScannedPages,
  }) async {
    final settingsNotifier = ref.read(settingsProvider.notifier);
    if (skipHeadersFooters != null) {
      await settingsNotifier.setSkipHeadersFooters(skipHeadersFooters);
    }
    if (fixHyphenation != null) {
      await settingsNotifier.setFixHyphenation(fixHyphenation);
    }
    if (autoOcrScannedPages != null) {
      await settingsNotifier.setAutoOcrScannedPages(autoOcrScannedPages);
    }

    final updated = ref.read(settingsProvider).settings;
    await _handler.updateExtractionOptions(
      PdfExtractionOptions(
        skipHeadersFooters: updated.skipHeadersFooters,
        fixHyphenation: updated.fixHyphenation,
        autoOcrScannedPages: updated.autoOcrScannedPages,
      ),
    );
  }

  Future<void> exportCurrentPageAudio() async {
    final doc = state.activeDocument;
    final page = state.currentPage;
    if (doc == null || page == null || page.isEmpty) {
      state = state.copyWith(
        infoMessage: 'There is no readable text on this page to export.',
      );
      return;
    }

    state = state.copyWith(
      isExportingAudio: true,
      clearError: true,
      clearInfo: true,
    );
    try {
      await _handler.pause();
      await _audioExporter.exportAndSharePage(
        documentTitle: doc.title,
        page: page,
      );
      state = state.copyWith(
        isExportingAudio: false,
        infoMessage: 'Exported Page ${page.pageIndex + 1} audio.',
      );
    } on AppException catch (e) {
      state = state.copyWith(
        isExportingAudio: false,
        errorMessage: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        isExportingAudio: false,
        errorMessage: 'Audio export failed: $e',
      );
    }
  }

  Future<void> play() async {
    await _ensureNotificationPermissionOnce();
    await _handler.play();
  }

  Future<void> playFromChunk(int chunkIndex) async {
    await _ensureNotificationPermissionOnce();
    await _handler.playFromChunk(chunkIndex);
  }

  Future<void> pause() => _handler.pause();
  Future<void> resume() => play();

  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stop() => _handler.stop();
  Future<void> nextSentence() => _handler.skipToNext();
  Future<void> previousSentence() => _handler.skipToPrevious();
  Future<void> nextPage() => _handler.nextPage();
  Future<void> previousPage() => _handler.previousPage();

  Future<void> setSpeed(double multiplier) async {
    await _handler.setSpeedMultiplier(multiplier);
    await ref.read(settingsProvider.notifier).setDefaultSpeed(multiplier);
  }

  Future<void> setPitch(double pitch) async {
    await _handler.setPitch(pitch);
    await ref.read(settingsProvider.notifier).setDefaultPitch(pitch);
  }

  Future<void> setVoice(TtsVoice voice) async {
    await _handler.setVoice(voice);
    await ref.read(settingsProvider.notifier).setDefaultVoice(voice);
  }

  void startSleepTimer(Duration duration) => _handler.startSleepTimer(duration);
  void setSleepTimerEndOfPage() => _handler.setSleepTimerEndOfPage();
  void cancelSleepTimer() => _handler.cancelSleepTimer();

  Future<void> recheckMissingVoice() async {
    await ref.read(settingsProvider.notifier).refreshVoices();
    await _handler.recheckMissingVoice();
  }
}
