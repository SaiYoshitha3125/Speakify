import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/bookmark.dart';
import 'package:speakify/state/providers.dart';

/// Opens the per-document Bookmarks modal sheet (add, jump to, delete).
Future<void> showBookmarksSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const BookmarksSheet(),
  );
}

class BookmarksSheet extends ConsumerStatefulWidget {
  const BookmarksSheet({super.key});

  @override
  ConsumerState<BookmarksSheet> createState() => _BookmarksSheetState();
}

class _BookmarksSheetState extends ConsumerState<BookmarksSheet> {
  final TextEditingController _labelController = TextEditingController();

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _addCurrentBookmark() async {
    final readerState = ref.read(readerProvider);
    final doc = readerState.activeDocument;
    final page = readerState.currentPage;
    if (doc == null) return;

    final pageIdx = readerState.progress.pageIndex;
    final chunkIdx = readerState.progress.chunkIndex;
    var snippet = 'Page ${pageIdx + 1}';
    if (page != null && chunkIdx >= 0 && chunkIdx < page.chunks.length) {
      final raw = page.chunks[chunkIdx].text;
      snippet = raw.length > 100 ? '${raw.substring(0, 97)}…' : raw;
    }

    await ref.read(bookmarksProvider.notifier).addBookmark(
          documentId: doc.id,
          pageIndex: pageIdx,
          sentenceIndex: chunkIdx,
          label: _labelController.text,
          snippet: snippet,
        );

    _labelController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final bookmarksState = ref.watch(bookmarksProvider);
    final readerState = ref.watch(readerProvider);
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Bookmarks', style: textTheme.titleLarge),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _labelController,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => unawaited(_addCurrentBookmark()),
                        decoration: InputDecoration(
                          isDense: true,
                          border: const OutlineInputBorder(),
                          hintText:
                              'Label (Page ${readerState.progress.pageIndex + 1}, Sentence ${readerState.progress.chunkIndex + 1})',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => unawaited(_addCurrentBookmark()),
                      icon: const Icon(Icons.bookmark_add, size: 18),
                      label: const Text('Save'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: bookmarksState.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : bookmarksState.bookmarks.isEmpty
                          ? Center(
                              child: Text(
                                'No bookmarks yet for this PDF.\nSave your current spot above.',
                                textAlign: TextAlign.center,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView.separated(
                              controller: scrollController,
                              itemCount: bookmarksState.bookmarks.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final Bookmark bm =
                                    bookmarksState.bookmarks[index];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        colorScheme.primaryContainer,
                                    foregroundColor:
                                        colorScheme.onPrimaryContainer,
                                    child: Text('${bm.pageIndex + 1}'),
                                  ),
                                  title: Text(
                                    bm.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    'Page ${bm.pageIndex + 1} • ${bm.snippet}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Delete bookmark',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 20,
                                    ),
                                    onPressed: () => unawaited(
                                      ref
                                          .read(bookmarksProvider.notifier)
                                          .deleteBookmark(bm),
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    unawaited(
                                      ref
                                          .read(readerProvider.notifier)
                                          .jumpToBookmark(bm),
                                    );
                                  },
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
