import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speakify/app.dart';
import 'package:speakify/audio/audio_focus_manager.dart';
import 'package:speakify/audio/speech_audio_handler.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/services/pdf/layout_analyzer.dart';
import 'package:speakify/services/pdf/ocr_service.dart';
import 'package:speakify/services/pdf/pdf_service.dart';
import 'package:speakify/services/pdf/sentence_chunker.dart';
import 'package:speakify/services/pdf/text_cleaner.dart';
import 'package:speakify/services/storage/app_database.dart';
import 'package:speakify/services/storage/settings_repository.dart';
import 'package:speakify/services/tts/tts_service.dart';
import 'package:speakify/state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Required by pdfrx before calling PdfDocument.openFile directly without a PdfViewer widget.
  await pdfrxFlutterInitialize();

  final prefs = await SharedPreferences.getInstance();
  final settingsRepository = SettingsRepository(prefs);
  final initialSettings = settingsRepository.load();

  final appDatabase = AppDatabase();
  await appDatabase.database;

  const layoutAnalyzer = LayoutAnalyzer();
  const textCleaner = TextCleaner();
  const sentenceChunker = SentenceChunker();
  final ocrService = OcrService(layoutAnalyzer: layoutAnalyzer);

  final pdfService = PdfService(
    layoutAnalyzer: layoutAnalyzer,
    textCleaner: textCleaner,
    chunker: sentenceChunker,
    ocrService: ocrService,
    loadCachedOcr: (docId, pageIdx) => appDatabase.getCachedOcrText(
      documentId: docId,
      pageIndex: pageIdx,
    ),
    saveCachedOcr: (docId, pageIdx, text) => appDatabase.saveCachedOcrText(
      documentId: docId,
      pageIndex: pageIdx,
      extractedText: text,
    ),
  );

  final ttsService = TtsService();
  final audioFocusManager = AudioFocusManager();

  final audioHandler = await AudioService.init<SpeechAudioHandler>(
    builder: () => SpeechAudioHandler(
      pdfService: pdfService,
      ttsService: ttsService,
      audioFocusManager: audioFocusManager,
      initialExtractionOptions: PdfExtractionOptions(
        skipHeadersFooters: initialSettings.skipHeadersFooters,
        fixHyphenation: initialSettings.fixHyphenation,
        autoOcrScannedPages: initialSettings.autoOcrScannedPages,
      ),
    ),
    config: const AudioServiceConfig(
      androidNotificationChannelId: AppConstants.audioNotificationChannelId,
      androidNotificationChannelName: AppConstants.audioNotificationChannelName,
      androidNotificationChannelDescription:
          'Controls for background PDF voice reading.',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );

  audioHandler.onPositionChanged = (doc, pageIndex, chunkIndex) {
    return appDatabase.updateReadingPosition(
      documentId: doc.id,
      pageIndex: pageIndex,
      sentenceIndex: chunkIndex,
    );
  };
  audioHandler.onAudioPrefsChanged = (doc) {
    return appDatabase.updateDocumentAudioPrefs(
      documentId: doc.id,
      speechSpeed: doc.speechSpeed,
      speechPitch: doc.speechPitch,
      voiceName: doc.voiceName,
      voiceLocale: doc.voiceLocale,
    );
  };

  runApp(
    ProviderScope(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(appDatabase),
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
        ocrServiceProvider.overrideWithValue(ocrService),
        pdfServiceProvider.overrideWithValue(pdfService),
        ttsServiceProvider.overrideWithValue(ttsService),
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const SpeakifyApp(),
    ),
  );
}
