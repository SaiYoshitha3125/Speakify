import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/models/pdf_document_record.dart';
import 'package:speakify/services/storage/app_database.dart';
import 'package:speakify/state/providers.dart';

class LibraryState {
  const LibraryState({
    this.documents = const <PdfDocumentRecord>[],
    this.isLoading = true,
  });

  final List<PdfDocumentRecord> documents;
  final bool isLoading;

  /// Most recently opened document—powers the "Resume where you left off" card.
  PdfDocumentRecord? get mostRecentDocument =>
      documents.isEmpty ? null : documents.first;

  LibraryState copyWith({
    List<PdfDocumentRecord>? documents,
    bool? isLoading,
  }) {
    return LibraryState(
      documents: documents ?? this.documents,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// Manages persisted Recent Documents stored in SQLite (`AppDatabase`).
class LibraryNotifier extends Notifier<LibraryState> {
  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  LibraryState build() {
    unawaited(Future<void>.microtask(refresh));
    return const LibraryState(isLoading: true);
  }

  Future<void> refresh() async {
    final docs = await _db.getRecentDocuments();
    state = LibraryState(documents: docs, isLoading: false);
  }

  Future<void> upsertDocument(PdfDocumentRecord record) async {
    await _db.upsertDocument(record);
    final others = state.documents.where((d) => d.id != record.id);
    state = state.copyWith(
      documents: <PdfDocumentRecord>[record, ...others],
      isLoading: false,
    );
  }

  /// Syncs an in-memory record update (such as live page/sentence progress) into
  /// the visible recent list without re-querying SQLite on every sentence.
  void updateInMemory(PdfDocumentRecord record) {
    final others = state.documents.where((d) => d.id != record.id);
    state = state.copyWith(
      documents: <PdfDocumentRecord>[record, ...others],
    );
  }

  Future<void> deleteDocument(PdfDocumentRecord record) async {
    final handler = ref.read(audioHandlerProvider);
    if (handler.currentSnapshot.activeDocument?.id == record.id) {
      await handler.stop();
    }

    await _db.deleteDocument(record.id);

    // Clean up our private cached copy of the PDF to reclaim storage space.
    try {
      final file = File(record.filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort file cleanup.
    }

    state = state.copyWith(
      documents: state.documents.where((d) => d.id != record.id).toList(),
    );
  }
}
