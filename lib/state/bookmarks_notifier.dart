import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/bookmark.dart';
import 'package:speakify/services/storage/app_database.dart';
import 'package:speakify/state/providers.dart';

class BookmarksState {
  const BookmarksState({
    this.documentId,
    this.bookmarks = const <Bookmark>[],
    this.isLoading = false,
  });

  final String? documentId;
  final List<Bookmark> bookmarks;
  final bool isLoading;

  BookmarksState copyWith({
    String? documentId,
    List<Bookmark>? bookmarks,
    bool? isLoading,
  }) {
    return BookmarksState(
      documentId: documentId ?? this.documentId,
      bookmarks: bookmarks ?? this.bookmarks,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// Manages per-document bookmarks persisted in SQLite.
class BookmarksNotifier extends Notifier<BookmarksState> {
  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  BookmarksState build() {
    final activeDocId = ref.watch(
      readerProvider.select((s) => s.activeDocument?.id),
    );
    if (activeDocId != null) {
      unawaited(Future<void>.microtask(() => loadForDocument(activeDocId)));
    }
    return BookmarksState(
      documentId: activeDocId,
      isLoading: activeDocId != null,
    );
  }

  Future<void> loadForDocument(String documentId) async {
    state = state.copyWith(documentId: documentId, isLoading: true);
    final items = await _db.getBookmarksForDocument(documentId);
    state = BookmarksState(
      documentId: documentId,
      bookmarks: items,
      isLoading: false,
    );
  }

  Future<void> addBookmark({
    required String documentId,
    required int pageIndex,
    required int sentenceIndex,
    required String label,
    required String snippet,
  }) async {
    final trimmedLabel = label.trim().isEmpty
        ? 'Page ${pageIndex + 1}, Sentence ${sentenceIndex + 1}'
        : label.trim();

    await _db.insertBookmark(
      Bookmark(
        documentId: documentId,
        pageIndex: pageIndex,
        sentenceIndex: sentenceIndex,
        label: trimmedLabel,
        snippet: snippet,
        createdAt: DateTime.now(),
      ),
    );
    await loadForDocument(documentId);
  }

  Future<void> deleteBookmark(Bookmark bookmark) async {
    final id = bookmark.id;
    if (id == null) return;
    await _db.deleteBookmark(id);
    state = state.copyWith(
      bookmarks: state.bookmarks.where((b) => b.id != id).toList(),
    );
  }
}
