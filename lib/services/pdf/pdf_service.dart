import 'dart:collection';

import 'package:pdfrx/pdfrx.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/services/pdf/layout_analyzer.dart';
import 'package:speakify/services/pdf/ocr_service.dart';
import 'package:speakify/services/pdf/sentence_chunker.dart';
import 'package:speakify/services/pdf/text_cleaner.dart';

/// Callback supplied by the UI/controller to prompt the user when a PDF is encrypted.
/// Returning null tells pdfrx that the user cancelled password entry.
typedef PdfPasswordPrompt = Future<String?> Function();

/// User-configurable options controlling layout reconstruction, cleaning, and OCR.
class PdfExtractionOptions {
  const PdfExtractionOptions({
    this.skipHeadersFooters = false,
    this.fixHyphenation = true,
    this.autoOcrScannedPages = false,
  });

  final bool skipHeadersFooters;
  final bool fixHyphenation;
  final bool autoOcrScannedPages;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PdfExtractionOptions &&
          other.skipHeadersFooters == skipHeadersFooters &&
          other.fixHyphenation == fixHyphenation &&
          other.autoOcrScannedPages == autoOcrScannedPages;

  @override
  int get hashCode =>
      Object.hash(skipHeadersFooters, fixHyphenation, autoOcrScannedPages);
}

/// Lazily loads a single active PDF via PDFium (`pdfrx`) and runs the full
/// single-page text pipeline:
///   pdfrx fragments -> LayoutAnalyzer (multi-column + header/footer strip)
///   -> TextCleaner (hyphenation & broken-line repair) -> SentenceChunker
///   with on-device ML Kit OCR fallback and SQLite OCR caching for scanned pages.
class PdfService {
  PdfService({
    LayoutAnalyzer? layoutAnalyzer,
    TextCleaner? textCleaner,
    SentenceChunker? chunker,
    OcrService? ocrService,
    this.loadCachedOcr,
    this.saveCachedOcr,
  })  : _layoutAnalyzer = layoutAnalyzer ?? const LayoutAnalyzer(),
        _textCleaner = textCleaner ?? const TextCleaner(),
        _chunker = chunker ?? const SentenceChunker(),
        _ocrService = ocrService ?? OcrService();

  final LayoutAnalyzer _layoutAnalyzer;
  final TextCleaner _textCleaner;
  final SentenceChunker _chunker;
  final OcrService _ocrService;

  /// Optional SQLite OCR cache hooks injected from main.dart.
  final Future<String?> Function(String documentId, int pageIndex)?
      loadCachedOcr;
  final Future<void> Function(String documentId, int pageIndex, String text)?
      saveCachedOcr;

  PdfDocument? _document;
  String? _activeFilePath;

  // Bounded LRU cache (at most 3 pages) to keep RAM usage constant on large PDFs.
  final LinkedHashMap<int, PageContent> _pageCache =
      LinkedHashMap<int, PageContent>();

  bool get hasOpenDocument => _document != null;
  int get pageCount => _document?.pages.length ?? 0;
  String? get activeFilePath => _activeFilePath;

  /// Opens [filePath] without extracting any page text up front.
  /// Returns the total page count on success.
  Future<int> openDocument(
    String filePath, {
    PdfPasswordPrompt? passwordProvider,
  }) async {
    await closeDocument();

    try {
      final doc = await PdfDocument.openFile(
        filePath,
        passwordProvider: passwordProvider,
        firstAttemptByEmptyPassword: true,
      );

      if (doc.pages.isEmpty) {
        await doc.dispose();
        throw const PdfCorruptException('This PDF contains zero readable pages.');
      }

      _document = doc;
      _activeFilePath = filePath;
      return doc.pages.length;
    } on PdfPasswordException catch (e) {
      throw PdfPasswordRequiredException(
        'This PDF is password-protected. Please enter the correct password to open it.',
        e,
      );
    } on AppException {
      rethrow;
    } catch (e) {
      throw PdfCorruptException(
        'Unable to open this PDF. It may be damaged or use an unsupported format.',
        e,
      );
    }
  }

  /// Clears cached page text (called when extraction options like header/footer
  /// skipping or hyphenation repair are toggled by the user).
  void clearPageCache() {
    _pageCache.clear();
  }

  /// Lazily extracts, reorders, cleans, and chunks text for a single [pageIndex].
  Future<PageContent> extractPage(
    int pageIndex, {
    required int maxChunkLength,
    String? documentId,
    PdfExtractionOptions options = const PdfExtractionOptions(),
  }) async {
    final doc = _document;
    if (doc == null) {
      throw const PdfCorruptException('No PDF document is currently open.');
    }
    if (pageIndex < 0 || pageIndex >= doc.pages.length) {
      throw RangeError.index(pageIndex, doc.pages, 'pageIndex');
    }

    final cached = _pageCache.remove(pageIndex);
    if (cached != null) {
      _pageCache[pageIndex] = cached;
      return cached;
    }

    final page = doc.pages[pageIndex];
    final structuredText = await page.loadStructuredText(ensureLoaded: true);

    String orderedText;
    if (structuredText.fragments.isNotEmpty) {
      final blocks = structuredText.fragments
          .map(
            (f) => LayoutBlock(
              text: f.text,
              left: f.bounds.left,
              top: f.bounds.top,
              right: f.bounds.right,
              bottom: f.bounds.bottom,
            ),
          )
          .toList();

      orderedText = _layoutAnalyzer.reconstructReadingOrder(
        blocks: blocks,
        pageWidth: page.width,
        pageHeight: page.height,
        skipHeadersFooters: options.skipHeadersFooters,
      );
    } else {
      orderedText = structuredText.fullText;
    }

    final cleaned = _textCleaner.clean(
      orderedText,
      fixHyphenation: options.fixHyphenation,
    );
    final chunks = _chunker.chunk(cleaned, maxChunkLength: maxChunkLength);

    if (chunks.isNotEmpty) {
      final content = PageContent(
        pageIndex: pageIndex,
        rawText: cleaned,
        chunks: chunks,
        hasTextLayer: true,
        isFromOcr: false,
      );
      _putInCache(pageIndex, content);
      return content;
    }

    // No embedded text layer on this page: check persistent SQLite OCR cache first.
    if (documentId != null && loadCachedOcr != null) {
      final cachedOcr = await loadCachedOcr!(documentId, pageIndex);
      if (cachedOcr != null && cachedOcr.trim().isNotEmpty) {
        final ocrCleaned = _textCleaner.clean(
          cachedOcr,
          fixHyphenation: options.fixHyphenation,
        );
        final ocrChunks =
            _chunker.chunk(ocrCleaned, maxChunkLength: maxChunkLength);
        if (ocrChunks.isNotEmpty) {
          final content = PageContent(
            pageIndex: pageIndex,
            rawText: ocrCleaned,
            chunks: ocrChunks,
            hasTextLayer: false,
            isFromOcr: true,
          );
          _putInCache(pageIndex, content);
          return content;
        }
      }
    }

    // If the user enabled auto-OCR fallback, run on-device ML Kit OCR now.
    if (options.autoOcrScannedPages) {
      return runOcrOnPage(
        pageIndex,
        maxChunkLength: maxChunkLength,
        documentId: documentId,
        options: options,
      );
    }

    // Otherwise report cleanly that this page has no embedded text layer so the
    // UI displays ScannedPageBanner with a one-tap "Run OCR" button.
    final emptyContent = PageContent(
      pageIndex: pageIndex,
      rawText: '',
      chunks: const [],
      hasTextLayer: false,
      isFromOcr: false,
    );
    _putInCache(pageIndex, emptyContent);
    return emptyContent;
  }

  /// Runs on-device ML Kit OCR on a single scanned page and caches the result.
  Future<PageContent> runOcrOnPage(
    int pageIndex, {
    required int maxChunkLength,
    String? documentId,
    PdfExtractionOptions options = const PdfExtractionOptions(),
  }) async {
    final doc = _document;
    if (doc == null) {
      throw const PdfCorruptException('No PDF document is currently open.');
    }
    if (pageIndex < 0 || pageIndex >= doc.pages.length) {
      throw RangeError.index(pageIndex, doc.pages, 'pageIndex');
    }

    final page = doc.pages[pageIndex];
    final recognized = await _ocrService.recognizePage(
      page,
      skipHeadersFooters: options.skipHeadersFooters,
    );

    if (documentId != null && saveCachedOcr != null && recognized.trim().isNotEmpty) {
      await saveCachedOcr!(documentId, pageIndex, recognized);
    }

    final cleaned = _textCleaner.clean(
      recognized,
      fixHyphenation: options.fixHyphenation,
    );
    final chunks = _chunker.chunk(cleaned, maxChunkLength: maxChunkLength);

    final content = PageContent(
      pageIndex: pageIndex,
      rawText: cleaned,
      chunks: chunks,
      hasTextLayer: false,
      isFromOcr: chunks.isNotEmpty,
    );
    _putInCache(pageIndex, content);
    return content;
  }

  void _putInCache(int pageIndex, PageContent content) {
    _pageCache.remove(pageIndex);
    _pageCache[pageIndex] = content;
    while (_pageCache.length > AppConstants.maxCachedPages) {
      _pageCache.remove(_pageCache.keys.first);
    }
  }

  /// Releases native PDFium memory and clears cached page text.
  Future<void> closeDocument() async {
    _pageCache.clear();
    _activeFilePath = null;
    final doc = _document;
    _document = null;
    if (doc != null) {
      await doc.dispose();
    }
  }

  Future<void> dispose() async {
    await closeDocument();
    await _ocrService.dispose();
  }
}
