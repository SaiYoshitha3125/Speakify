import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/models/text_chunk.dart';

/// Splits page text into natural sentence-sized [TextChunk] items while strictly
/// honoring the TTS engine's maximum input length.
class SentenceChunker {
  const SentenceChunker();

  static const Set<String> _abbreviations = <String>{
    'mr.',
    'mrs.',
    'ms.',
    'dr.',
    'prof.',
    'sr.',
    'jr.',
    'st.',
    'vs.',
    'etc.',
    'e.g.',
    'i.e.',
    'fig.',
    'no.',
    'vol.',
    'inc.',
    'ltd.',
    'co.',
    'u.s.',
    'u.k.',
    'jan.',
    'feb.',
    'mar.',
    'apr.',
    'jun.',
    'jul.',
    'aug.',
    'sep.',
    'sept.',
    'oct.',
    'nov.',
    'dec.',
  };

  /// Splits [rawText] into speakable chunks, none longer than [maxChunkLength].
  List<TextChunk> chunk(
    String rawText, {
    int maxChunkLength = AppConstants.preferredMaxChunkLength,
  }) {
    final safeMax = maxChunkLength < 50 ? 50 : maxChunkLength;
    final normalized = _normalizeText(rawText);
    if (normalized.isEmpty) return const <TextChunk>[];

    final rawSentences = _splitIntoSentences(normalized);
    final chunks = <TextChunk>[];
    var runningOffset = 0;

    for (final sentence in rawSentences) {
      final pieces = sentence.length <= safeMax
          ? <String>[sentence]
          : _splitOversizedSentence(sentence, safeMax);

      for (final piece in pieces) {
        final cleaned = piece.trim();
        if (cleaned.isEmpty) continue;

        final foundAt = normalized.indexOf(cleaned, runningOffset);
        final start = foundAt >= 0 ? foundAt : runningOffset;
        final end = start + cleaned.length;
        runningOffset = end;

        chunks.add(
          TextChunk(
            index: chunks.length,
            text: cleaned,
            startOffset: start,
            endOffset: end,
          ),
        );
      }
    }

    return chunks;
  }

  /// Normalizes line endings and excessive spacing while preserving paragraph breaks.
  String _normalizeText(String input) {
    final unifiedNewlines = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        // Replace non-breaking spaces and form feeds with standard spaces
        .replaceAll('\u00A0', ' ')
        .replaceAll('\f', '\n\n');

    final paragraphs = unifiedNewlines.split(RegExp(r'\n\s*\n+'));
    final cleanedParagraphs = <String>[];

    for (final para in paragraphs) {
      // Collapse internal single line breaks and multiple spaces into single spaces
      final collapsed = para.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (collapsed.isNotEmpty) {
        cleanedParagraphs.add(collapsed);
      }
    }

    return cleanedParagraphs.join('\n\n');
  }

  List<String> _splitIntoSentences(String text) {
    final sentences = <String>[];
    final paragraphs = text.split('\n\n');

    for (final paragraph in paragraphs) {
      var start = 0;
      var i = 0;

      while (i < paragraph.length) {
        final ch = paragraph[i];

        // Standard and CJK sentence-ending punctuation
        final isWesternEnd = ch == '.' || ch == '!' || ch == '?';
        final isCjkEnd = ch == '。' || ch == '！' || ch == '？';

        if (isCjkEnd) {
          final segment = paragraph.substring(start, i + 1).trim();
          if (segment.isNotEmpty) sentences.add(segment);
          i++;
          start = i;
          continue;
        }

        if (isWesternEnd) {
          // Consume trailing punctuation/closing quotes (e.g., `...`, `?!"`, `.)`)
          var end = i;
          while (end + 1 < paragraph.length &&
              _isTrailingEndChar(paragraph[end + 1])) {
            end++;
          }

          final isAtEnd = end + 1 >= paragraph.length;
          final followedBySpace = !isAtEnd && paragraph[end + 1] == ' ';

          if ((isAtEnd || followedBySpace) &&
              !_isFalseSentenceBreak(paragraph, i)) {
            final segment = paragraph.substring(start, end + 1).trim();
            if (segment.isNotEmpty) sentences.add(segment);
            i = end + 1;
            while (i < paragraph.length && paragraph[i] == ' ') {
              i++;
            }
            start = i;
            continue;
          }

          i = end + 1;
          continue;
        }

        i++;
      }

      if (start < paragraph.length) {
        final remainder = paragraph.substring(start).trim();
        if (remainder.isNotEmpty) sentences.add(remainder);
      }
    }

    return sentences;
  }

  bool _isTrailingEndChar(String ch) {
    return ch == '.' ||
        ch == '!' ||
        ch == '?' ||
        ch == '"' ||
        ch == "'" ||
        ch == '”' ||
        ch == '’' ||
        ch == ')' ||
        ch == ']';
  }

  /// Avoids splitting on decimals (`3.14`), abbreviations (`Dr.`), or single initials (`J. K.`).
  bool _isFalseSentenceBreak(String text, int periodIndex) {
    if (text[periodIndex] != '.') return false;

    // Decimal number like "3.14"
    if (periodIndex > 0 &&
        periodIndex + 1 < text.length &&
        _isDigit(text[periodIndex - 1]) &&
        _isDigit(text[periodIndex + 1])) {
      return true;
    }

    // Extract the word ending at this period
    var wordStart = periodIndex;
    while (wordStart > 0 && !RegExp(r'\s').hasMatch(text[wordStart - 1])) {
      wordStart--;
    }
    final token = text
        .substring(wordStart, periodIndex + 1)
        .replaceAll(RegExp(r'^["(\[]+'), '')
        .toLowerCase();

    if (_abbreviations.contains(token)) return true;

    // Single capital initial such as "J." in "J. R. R. Tolkien"
    if (token.length == 2 && RegExp(r'^[a-z]\.$').hasMatch(token)) {
      return true;
    }

    return false;
  }

  bool _isDigit(String ch) => ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;

  /// Splits an oversized sentence (e.g., legal run-on or table) safely below [maxLen].
  List<String> _splitOversizedSentence(String sentence, int maxLen) {
    final result = <String>[];
    var remaining = sentence.trim();

    while (remaining.length > maxLen) {
      final window = remaining.substring(0, maxLen);

      // 1. Prefer splitting at a clause boundary (; : , —)
      var splitAt = _lastIndexOfAny(window, const <String>['; ', ': ', ', ', ' — ']);
      if (splitAt >= maxLen ~/ 3) {
        splitAt += 1; // keep punctuation with left chunk
      } else {
        // 2. Fall back to the last whitespace boundary
        splitAt = window.lastIndexOf(' ');
      }

      // 3. Hard split if there is no whitespace at all (e.g., a long URL/hash)
      if (splitAt <= 0) {
        splitAt = maxLen;
      }

      result.add(remaining.substring(0, splitAt).trim());
      remaining = remaining.substring(splitAt).trim();
    }

    if (remaining.isNotEmpty) {
      result.add(remaining);
    }
    return result;
  }

  int _lastIndexOfAny(String haystack, List<String> needles) {
    var best = -1;
    for (final needle in needles) {
      final idx = haystack.lastIndexOf(needle);
      if (idx > best) best = idx;
    }
    return best;
  }
}
