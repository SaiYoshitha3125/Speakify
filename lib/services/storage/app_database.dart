import 'package:path/path.dart' as p;
import 'package:speakify/models/bookmark.dart';
import 'package:speakify/models/pdf_document_record.dart';
import 'package:sqflite/sqflite.dart';

/// Local SQLite database storing recent PDFs, per-document reading position &
/// voice/speed/pitch settings, bookmarks (Phase 4), and cached OCR text (Phase 4).
class AppDatabase {
  static const String _dbName = 'speakify.db';
  static const int _dbVersion = 1;

  static const String documentsTable = 'documents';
  static const String bookmarksTable = 'bookmarks';
  static const String ocrCacheTable = 'ocr_cache';

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;

    final databasesPath = await getDatabasesPath();
    final dbPath = p.join(databasesPath, _dbName);

    _db = await openDatabase(
      dbPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $documentsTable (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            file_path TEXT NOT NULL,
            page_count INTEGER NOT NULL,
            last_page_index INTEGER NOT NULL DEFAULT 0,
            last_sentence_index INTEGER NOT NULL DEFAULT 0,
            speech_speed REAL NOT NULL DEFAULT 1.0,
            speech_pitch REAL NOT NULL DEFAULT 1.0,
            voice_name TEXT,
            voice_locale TEXT,
            last_opened_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_documents_last_opened
          ON $documentsTable (last_opened_at DESC)
        ''');

        await db.execute('''
          CREATE TABLE $bookmarksTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            sentence_index INTEGER NOT NULL,
            label TEXT NOT NULL,
            snippet TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            FOREIGN KEY (document_id) REFERENCES $documentsTable(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_bookmarks_document
          ON $bookmarksTable (document_id, page_index, sentence_index)
        ''');

        await db.execute('''
          CREATE TABLE $ocrCacheTable (
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            extracted_text TEXT NOT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (document_id, page_index),
            FOREIGN KEY (document_id) REFERENCES $documentsTable(id) ON DELETE CASCADE
          )
        ''');
      },
    );

    return _db!;
  }

  /// Inserts or replaces a document record while keeping all per-document preferences.
  Future<void> upsertDocument(PdfDocumentRecord record) async {
    final db = await database;
    await db.insert(
      documentsTable,
      record.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Fast partial update called on every sentence transition, pause, or stop.
  Future<void> updateReadingPosition({
    required String documentId,
    required int pageIndex,
    required int sentenceIndex,
  }) async {
    final db = await database;
    await db.update(
      documentsTable,
      <String, Object?>{
        'last_page_index': pageIndex,
        'last_sentence_index': sentenceIndex,
        'last_opened_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[documentId],
    );
  }

  /// Persists per-document speed, pitch, and selected voice.
  Future<void> updateDocumentAudioPrefs({
    required String documentId,
    required double speechSpeed,
    required double speechPitch,
    required String? voiceName,
    required String? voiceLocale,
  }) async {
    final db = await database;
    await db.update(
      documentsTable,
      <String, Object?>{
        'speech_speed': speechSpeed,
        'speech_pitch': speechPitch,
        'voice_name': voiceName,
        'voice_locale': voiceLocale,
      },
      where: 'id = ?',
      whereArgs: <Object?>[documentId],
    );
  }

  Future<List<PdfDocumentRecord>> getRecentDocuments({int limit = 50}) async {
    final db = await database;
    final rows = await db.query(
      documentsTable,
      orderBy: 'last_opened_at DESC',
      limit: limit,
    );
    return rows.map(PdfDocumentRecord.fromDbMap).toList();
  }

  Future<PdfDocumentRecord?> getDocumentById(String id) async {
    final db = await database;
    final rows = await db.query(
      documentsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PdfDocumentRecord.fromDbMap(rows.first);
  }

  Future<PdfDocumentRecord?> getMostRecentDocument() async {
    final recent = await getRecentDocuments(limit: 1);
    return recent.isEmpty ? null : recent.first;
  }

  Future<void> deleteDocument(String id) async {
    final db = await database;
    await db.delete(
      documentsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  // ---------------------------------------------------------------------------
  // Bookmarks CRUD
  // ---------------------------------------------------------------------------

  Future<Bookmark> insertBookmark(Bookmark bookmark) async {
    final db = await database;
    final id = await db.insert(bookmarksTable, bookmark.toDbMap());
    return Bookmark(
      id: id,
      documentId: bookmark.documentId,
      pageIndex: bookmark.pageIndex,
      sentenceIndex: bookmark.sentenceIndex,
      label: bookmark.label,
      snippet: bookmark.snippet,
      createdAt: bookmark.createdAt,
    );
  }

  Future<List<Bookmark>> getBookmarksForDocument(String documentId) async {
    final db = await database;
    final rows = await db.query(
      bookmarksTable,
      where: 'document_id = ?',
      whereArgs: <Object?>[documentId],
      orderBy: 'page_index ASC, sentence_index ASC, created_at DESC',
    );
    return rows.map(Bookmark.fromDbMap).toList();
  }

  Future<void> deleteBookmark(int bookmarkId) async {
    final db = await database;
    await db.delete(
      bookmarksTable,
      where: 'id = ?',
      whereArgs: <Object?>[bookmarkId],
    );
  }

  // ---------------------------------------------------------------------------
  // Per-page OCR cache (prevents re-running ML Kit on previously scanned pages)
  // ---------------------------------------------------------------------------

  Future<String?> getCachedOcrText({
    required String documentId,
    required int pageIndex,
  }) async {
    final db = await database;
    final rows = await db.query(
      ocrCacheTable,
      columns: const <String>['extracted_text'],
      where: 'document_id = ? AND page_index = ?',
      whereArgs: <Object?>[documentId, pageIndex],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['extracted_text'] as String?;
  }

  Future<void> saveCachedOcrText({
    required String documentId,
    required int pageIndex,
    required String extractedText,
  }) async {
    final db = await database;
    await db.insert(
      ocrCacheTable,
      <String, Object?>{
        'document_id': documentId,
        'page_index': pageIndex,
        'extracted_text': extractedText,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
