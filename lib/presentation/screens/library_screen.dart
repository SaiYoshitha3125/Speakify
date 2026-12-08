import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/pdf_document_record.dart';
import 'package:speakify/presentation/screens/reader_screen.dart';
import 'package:speakify/presentation/widgets/battery_optimization_banner.dart';
import 'package:speakify/presentation/widgets/password_dialog.dart';
import 'package:speakify/state/providers.dart';

/// Home screen backed by SQLite persistence:
///  - "Resume where you left off" card (survives app kill & device restart)
///  - Live mini-player when returning while a PDF plays in background
///  - Persistent Recent Documents list with delete support
///  - Theme (Light/Dark/System) switcher and OS PDF file picker
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  Future<void> _pickAndOpen(BuildContext context, WidgetRef ref) async {
    var attempts = 0;
    final opened = await ref.read(readerProvider.notifier).pickAndOpenPdf(
      passwordProvider: () {
        final isRetry = attempts > 0;
        attempts++;
        return showPdfPasswordDialog(context, isRetry: isRetry);
      },
    );

    if (opened && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ReaderScreen()),
      );
    }
  }

  Future<void> _openExisting(
    BuildContext context,
    WidgetRef ref,
    PdfDocumentRecord record, {
    bool autoPlay = false,
  }) async {
    final active = ref.read(readerProvider).activeDocument;
    if (active != null && active.id == record.id) {
      if (autoPlay && !ref.read(readerProvider).isPlaying) {
        await ref.read(readerProvider.notifier).play();
      }
      if (context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ReaderScreen()),
        );
      }
      return;
    }

    var attempts = 0;
    final opened = await ref.read(readerProvider.notifier).openRecord(
      record,
      autoPlay: autoPlay,
      passwordProvider: () {
        final isRetry = attempts > 0;
        attempts++;
        return showPdfPasswordDialog(context, isRetry: isRetry);
      },
    );

    if (opened && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ReaderScreen()),
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PdfDocumentRecord record,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from Recent?'),
        content: Text(
          'Remove "${record.title}" and its saved reading position from Speakify? Your original file elsewhere on the device is not affected.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(libraryProvider.notifier).deleteDocument(record);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryState = ref.watch(libraryProvider);
    final readerState = ref.watch(readerProvider);
    final themeMode = ref.watch(settingsProvider.select((s) => s.settings.themeMode));
    final notifier = ref.read(readerProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final activeDoc = readerState.activeDocument;
    final resumeCandidate = activeDoc == null ? libraryState.mostRecentDocument : null;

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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Speakify'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Theme: ${themeMode.name} (tap to switch)',
            onPressed: () =>
                unawaited(ref.read(settingsProvider.notifier).cycleThemeMode()),
            icon: Icon(
              switch (themeMode) {
                ThemeMode.dark => Icons.dark_mode,
                ThemeMode.light => Icons.light_mode,
                ThemeMode.system => Icons.brightness_auto,
              },
            ),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              const BatteryOptimizationBanner(),
              if (activeDoc != null)
                _NowPlayingMiniBar(
                  document: activeDoc,
                  isPlaying: readerState.isPlaying,
                  onTap: () {
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ReaderScreen(),
                        ),
                      ),
                    );
                  },
                  onTogglePlayPause: () => unawaited(notifier.togglePlayPause()),
                )
              else if (resumeCandidate != null)
                _ResumeWhereYouLeftOffCard(
                  document: resumeCandidate,
                  onResume: () => unawaited(
                    _openExisting(context, ref, resumeCandidate, autoPlay: true),
                  ),
                  onOpenWithoutPlaying: () => unawaited(
                    _openExisting(context, ref, resumeCandidate, autoPlay: false),
                  ),
                ),
              Expanded(
                child: libraryState.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : libraryState.documents.isEmpty
                        ? _EmptyLibraryView(
                            onPickPdf: () => _pickAndOpen(context, ref),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                            itemCount: libraryState.documents.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final doc = libraryState.documents[index];
                              final isActive = activeDoc?.id == doc.id;
                              return Card(
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: isActive
                                        ? colorScheme.primary
                                        : colorScheme.primaryContainer,
                                    foregroundColor: isActive
                                        ? colorScheme.onPrimary
                                        : colorScheme.onPrimaryContainer,
                                    child: Icon(
                                      isActive && readerState.isPlaying
                                          ? Icons.graphic_eq
                                          : Icons.picture_as_pdf,
                                    ),
                                  ),
                                  title: Text(
                                    doc.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    'Page ${doc.lastPageIndex + 1} of ${doc.pageCount}  •  ${doc.speechSpeed.toStringAsFixed(2)}x',
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Remove from recent',
                                    icon: const Icon(Icons.delete_outline, size: 20),
                                    onPressed: () =>
                                        unawaited(_confirmDelete(context, ref, doc)),
                                  ),
                                  onTap: () => unawaited(
                                    _openExisting(context, ref, doc),
                                  ),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
          if (readerState.isOpeningDocument)
            Container(
              color: Colors.black26,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Opening PDF…'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: readerState.isOpeningDocument
            ? null
            : () => unawaited(_pickAndOpen(context, ref)),
        icon: const Icon(Icons.folder_open),
        label: const Text('Open PDF'),
      ),
    );
  }
}

class _ResumeWhereYouLeftOffCard extends StatelessWidget {
  const _ResumeWhereYouLeftOffCard({
    required this.document,
    required this.onResume,
    required this.onOpenWithoutPlaying,
  });

  final PdfDocumentRecord document;
  final VoidCallback onResume;
  final VoidCallback onOpenWithoutPlaying;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Card(
        color: colorScheme.primaryContainer,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onOpenWithoutPlaying,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Resume where you left off',
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  document.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Page ${document.lastPageIndex + 1} of ${document.pageCount}  •  Sentence ${document.lastSentenceIndex + 1}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: onResume,
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Resume Reading'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingMiniBar extends StatelessWidget {
  const _NowPlayingMiniBar({
    required this.document,
    required this.isPlaying,
    required this.onTap,
    required this.onTogglePlayPause,
  });

  final PdfDocumentRecord document;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onTogglePlayPause;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Material(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  isPlaying ? Icons.volume_up_rounded : Icons.pause_circle_outline,
                  color: colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        document.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      Text(
                        'Page ${document.lastPageIndex + 1} of ${document.pageCount}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onTogglePlayPause,
                  color: colorScheme.onPrimaryContainer,
                  icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({required this.onPickPdf});

  final VoidCallback onPickPdf;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.record_voice_over_rounded,
              size: 72,
              color: colorScheme.primary,
            ),
            const SizedBox(height: 20),
            Text(
              'Listen to any PDF',
              style: textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Pick a PDF from your device, or use "Open with" or "Share" from WhatsApp, Gmail, or Google Drive.',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onPickPdf,
              icon: const Icon(Icons.file_open),
              label: const Text('Choose a PDF'),
            ),
          ],
        ),
      ),
    );
  }
}
