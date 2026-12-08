/// A single sentence-sized (or engine-safe sub-sentence) unit queued to TTS.
class TextChunk {
  const TextChunk({
    required this.index,
    required this.text,
    required this.startOffset,
    required this.endOffset,
  });

  /// Zero-based index within the owning page's chunk list.
  final int index;

  /// Clean text sent directly to the native TTS engine.
  final String text;

  /// Character offset within the page's normalized full text (for highlight/bookmarks).
  final int startOffset;
  final int endOffset;
}
