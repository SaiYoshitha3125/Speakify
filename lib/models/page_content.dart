import 'package:speakify/models/text_chunk.dart';

/// Lazily extracted text content for a single PDF page.
class PageContent {
  const PageContent({
    required this.pageIndex,
    required this.rawText,
    required this.chunks,
    required this.hasTextLayer,
    this.isFromOcr = false,
  });

  /// Zero-based page index (page 1 in UI = pageIndex 0).
  final int pageIndex;
  final String rawText;
  final List<TextChunk> chunks;

  /// False when the PDF page contains no embedded text layer (scanned/blank).
  final bool hasTextLayer;

  /// True when [chunks] were populated via on-device ML Kit OCR fallback.
  final bool isFromOcr;

  bool get isEmpty => chunks.isEmpty;
}
