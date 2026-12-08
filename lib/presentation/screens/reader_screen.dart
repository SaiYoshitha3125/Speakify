import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/models/speech_progress.dart';
import 'package:speakify/presentation/widgets/bookmarks_sheet.dart';
import 'package:speakify/presentation/widgets/page_seek_bar.dart';
import 'package:speakify/presentation/widgets/player_controls_bar.dart';
import 'package:speakify/presentation/widgets/scanned_page_banner.dart';
import 'package:speakify/presentation/widgets/sentence_list_view.dart';
import 'package:speakify/presentation/widgets/sleep_timer_sheet.dart';
import 'package:speakify/presentation/widgets/voice_settings_sheet.dart';
import 'package:speakify/state/providers.dart';

/// Displays lazily extracted sentences for the current PDF page with live
/// word & sentence highlighting, auto-scroll, on-device OCR fallback, bookmarks,
/// audio file export, sleep timer, dark mode toggle, and full TTS controls.
class ReaderScreen extends ConsumerWidget {
  const ReaderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readerState = ref.watch(readerProvider);
    final themeMode =
        ref.watch(settingsProvider.select((s) => s.settings.themeMode));
    final notifier = ref.read(readerProvider.notifier);
    final doc = readerState.activeDocument;
    final page = readerState.currentPage;
    final progress = readerState.progress;
    final colorScheme = Theme.of(context).colorScheme;

    ref.listen<String?>(
      readerProvider.select((s) => s.errorMessage),
      (_, nextError) {
        if (nextError != null && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(nextError),
                backgroundColor: colorScheme.error,
              ),
            );
          notifier.clearMessages();
        }
      },
    );

    ref.listen<String?>(
      readerProvider.select((s) => s.infoMessage),
      (_, nextInfo) {
        if (nextInfo != null && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(nextInfo)));
          notifier.clearMessages();
        }
      },
    );

    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Reader')),
        body: const Center(child: Text('No document loaded.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          doc.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bookmarks',
            onPressed: () => unawaited(showBookmarksSheet(context)),
            icon: const Icon(Icons.bookmarks_outlined),
          ),
          IconButton(
            tooltip: 'Voice, speed, pitch & PDF cleanup',
            onPressed: () => unawaited(showVoiceSettingsSheet(context)),
            icon: const Icon(Icons.record_voice_over_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (value) {
              switch (value) {
                case 'export_audio':
                  unawaited(notifier.exportCurrentPageAudio());
                case 'theme':
                  unawaited(
                    ref.read(settingsProvider.notifier).cycleThemeMode(),
                  );
                case 'ocr':
                  unawaited(notifier.runOcrOnCurrentPage(autoPlay: false));
              }
            },
            itemBuilder: (context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'export_audio',
                enabled: !readerState.isExportingAudio &&
                    (page?.chunks.isNotEmpty ?? false),
                child: const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.audio_file_outlined),
                  title: Text('Export page as audio'),
                ),
              ),
              PopupMenuItem<String>(
                value: 'ocr',
                enabled: !readerState.isRunningOcr,
                child: const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.document_scanner_outlined),
                  title: Text('Run OCR on this page'),
                ),
              ),
              PopupMenuItem<String>(
                value: 'theme',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    switch (themeMode) {
                      ThemeMode.dark => Icons.dark_mode,
                      ThemeMode.light => Icons.light_mode,
                      ThemeMode.system => Icons.brightness_auto,
                    },
                  ),
                  title: Text('Theme: ${themeMode.name}'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (readerState.isExportingAudio)
            const LinearProgressIndicator(minHeight: 3),
          if (readerState.missingLanguageCode != null)
            _MissingLanguageBanner(
              languageCode: readerState.missingLanguageCode!,
              onOpenVoiceSettings: () =>
                  unawaited(showVoiceSettingsSheet(context)),
            ),
          if (page != null && page.isFromOcr)
            Container(
              width: double.infinity,
              color: colorScheme.tertiaryContainer.withValues(alpha: 0.65),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.auto_fix_high,
                    size: 16,
                    color: colorScheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Text extracted via on-device OCR (cached)',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colorScheme.onTertiaryContainer,
                        ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _buildPageBody(
              context: context,
              page: page,
              progress: progress,
              isLoading: readerState.isLoadingPage,
              isRunningOcr: readerState.isRunningOcr,
              canGoNextPage: progress.pageIndex + 1 < doc.pageCount,
              onSentenceTap: (idx) => unawaited(notifier.playFromChunk(idx)),
              onRunOcr: () =>
                  unawaited(notifier.runOcrOnCurrentPage(autoPlay: false)),
              onRunOcrAndPlay: () =>
                  unawaited(notifier.runOcrOnCurrentPage(autoPlay: true)),
              onNextPage: () => unawaited(notifier.nextPage()),
            ),
          ),
          const Divider(height: 1),
          PageSeekBar(
            currentPageIndex: progress.pageIndex,
            pageCount: doc.pageCount,
            onPageSelected: (targetPage) => unawaited(
              notifier.goToPage(
                targetPage,
                autoPlay: readerState.isPlaying,
              ),
            ),
          ),
          PlayerControlsBar(
            isPlaying: readerState.isPlaying,
            isLoading: readerState.isLoadingPage || readerState.isRunningOcr,
            canGoPrevPage: progress.pageIndex > 0,
            canGoNextPage: progress.pageIndex + 1 < doc.pageCount,
            speechSpeed: readerState.speechSpeed,
            sleepTimer: readerState.sleepTimer,
            onTogglePlayPause: () => unawaited(notifier.togglePlayPause()),
            onStop: () => unawaited(notifier.stop()),
            onPreviousSentence: () => unawaited(notifier.previousSentence()),
            onNextSentence: () => unawaited(notifier.nextSentence()),
            onPreviousPage: () => unawaited(notifier.previousPage()),
            onNextPage: () => unawaited(notifier.nextPage()),
            onOpenVoiceSettings: () =>
                unawaited(showVoiceSettingsSheet(context)),
            onOpenSleepTimer: () => unawaited(showSleepTimerSheet(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildPageBody({
    required BuildContext context,
    required PageContent? page,
    required SpeechProgress progress,
    required bool isLoading,
    required bool isRunningOcr,
    required bool canGoNextPage,
    required ValueChanged<int> onSentenceTap,
    required VoidCallback onRunOcr,
    required VoidCallback onRunOcrAndPlay,
    required VoidCallback onNextPage,
  }) {
    if (isLoading || page == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Extracting page text…'),
          ],
        ),
      );
    }

    if (page.isEmpty) {
      return ScannedPageBanner(
        pageNumber: page.pageIndex + 1,
        isRunningOcr: isRunningOcr,
        canGoNextPage: canGoNextPage,
        onRunOcr: onRunOcr,
        onRunOcrAndPlay: onRunOcrAndPlay,
        onNextPage: onNextPage,
      );
    }

    return SentenceListView(
      page: page,
      progress: progress,
      onSentenceTap: onSentenceTap,
    );
  }
}

class _MissingLanguageBanner extends StatelessWidget {
  const _MissingLanguageBanner({
    required this.languageCode,
    required this.onOpenVoiceSettings,
  });

  final String languageCode;
  final VoidCallback onOpenVoiceSettings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.translate_rounded,
              size: 18,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'No voice installed for "${languageCode.toUpperCase()}". Install one for proper pronunciation.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
              ),
            ),
            TextButton(
              onPressed: onOpenVoiceSettings,
              child: const Text('Install'),
            ),
          ],
        ),
      ),
    );
  }
}
