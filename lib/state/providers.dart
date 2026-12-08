import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/audio/speech_audio_handler.dart';
import 'package:speakify/services/pdf/layout_analyzer.dart';
import 'package:speakify/services/pdf/ocr_service.dart';
import 'package:speakify/services/pdf/pdf_service.dart';
import 'package:speakify/services/pdf/sentence_chunker.dart';
import 'package:speakify/services/pdf/text_cleaner.dart';
import 'package:speakify/services/platform/pdf_intent_service.dart';
import 'package:speakify/services/platform/system_actions_service.dart';
import 'package:speakify/services/storage/app_database.dart';
import 'package:speakify/services/storage/document_importer.dart';
import 'package:speakify/services/storage/settings_repository.dart';
import 'package:speakify/services/tts/audio_export_service.dart';
import 'package:speakify/services/tts/tts_service.dart';
import 'package:speakify/state/bookmarks_notifier.dart';
import 'package:speakify/state/library_notifier.dart';
import 'package:speakify/state/reader_notifier.dart';
import 'package:speakify/state/settings_notifier.dart';

final pdfIntentServiceProvider = Provider<PdfIntentService>((ref) {
  return PdfIntentService();
});

final systemActionsServiceProvider = Provider<SystemActionsService>((ref) {
  return SystemActionsService();
});

final documentImporterProvider = Provider<DocumentImporter>((ref) {
  return DocumentImporter();
});

final layoutAnalyzerProvider = Provider<LayoutAnalyzer>((ref) {
  return const LayoutAnalyzer();
});

final textCleanerProvider = Provider<TextCleaner>((ref) {
  return const TextCleaner();
});

final sentenceChunkerProvider = Provider<SentenceChunker>((ref) {
  return const SentenceChunker();
});

final ocrServiceProvider = Provider<OcrService>((ref) {
  final service = OcrService(layoutAnalyzer: ref.watch(layoutAnalyzerProvider));
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'appDatabaseProvider must be overridden in ProviderScope from main.dart',
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  throw UnimplementedError(
    'settingsRepositoryProvider must be overridden in ProviderScope from main.dart',
  );
});

final pdfServiceProvider = Provider<PdfService>((ref) {
  final service = PdfService(
    layoutAnalyzer: ref.watch(layoutAnalyzerProvider),
    textCleaner: ref.watch(textCleanerProvider),
    chunker: ref.watch(sentenceChunkerProvider),
    ocrService: ref.watch(ocrServiceProvider),
  );
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

final audioExportServiceProvider = Provider<AudioExportService>((ref) {
  return AudioExportService(ttsService: ref.watch(ttsServiceProvider));
});

/// Overridden in `main.dart` with the singleton instance created by `AudioService.init`.
final audioHandlerProvider = Provider<SpeechAudioHandler>((ref) {
  throw UnimplementedError(
    'audioHandlerProvider must be overridden in ProviderScope from main.dart',
  );
});

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(
  SettingsNotifier.new,
);

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

final readerProvider = NotifierProvider<ReaderNotifier, ReaderState>(
  ReaderNotifier.new,
);

final bookmarksProvider = NotifierProvider<BookmarksNotifier, BookmarksState>(
  BookmarksNotifier.new,
);
