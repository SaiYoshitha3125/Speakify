/// Repairs common PDF extraction artifacts before sentence chunking:
///  - Soft hyphens & end-of-line word hyphenation (`compre-\nhension` -> `comprehension`)
///  - Hard mid-sentence line wraps while preserving paragraph breaks and list items
class TextCleaner {
  const TextCleaner();

  static final RegExp _bulletOrNumberedLine = RegExp(
    r'^\s*([•▪◦●\-–—\*]|\(?\d+[\.\)]|[a-zA-Z][\.\)])\s+',
  );

  /// Cleans [rawText] according to [fixHyphenation].
  String clean(
    String rawText, {
    bool fixHyphenation = true,
  }) {
    if (rawText.trim().isEmpty) return '';

    // Normalize newlines and remove invisible soft hyphens / zero-width spaces.
    var text = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u200B', '')
        .replaceAll('\f', '\n\n');

    if (fixHyphenation) {
      text = _repairHyphenatedLineBreaks(text);
    }

    // Remove remaining stray soft hyphens after line-break repair.
    text = text.replaceAll('\u00AD', '');

    return _joinBrokenLines(text);
  }

  /// Joins words hyphenated across a line break (e.g., `"algo-\nrithm"` -> `"algorithm"`),
  /// while keeping genuine hyphens before numbers or capitalized words (`"COVID-\n19"`).
  String _repairHyphenatedLineBreaks(String input) {
    // Lowercase continuation after hyphen at line break: almost always a wrap split.
    var result = input.replaceAllMapped(
      RegExp(r'([A-Za-z]{2,})[\-\u00AD\u2010]\s*\n\s*([a-z]{2,})'),
      (match) => '${match.group(1)}${match.group(2)}',
    );

    // Hyphen followed by digits or uppercase (e.g., "COVID-\n19"): keep hyphen, remove newline.
    result = result.replaceAllMapped(
      RegExp(r'([A-Za-z0-9]{2,})[\-\u2010]\s*\n\s*([A-Z0-9])'),
      (match) => '${match.group(1)}-${match.group(2)}',
    );

    return result;
  }

  /// Collapses single hard line wraps inside paragraphs into spaces, while
  /// preserving double-newline paragraph breaks and list items.
  String _joinBrokenLines(String input) {
    final paragraphs = input.split(RegExp(r'\n\s*\n+'));
    final cleanedParagraphs = <String>[];

    for (final rawPara in paragraphs) {
      final lines = rawPara
          .split('\n')
          .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
          .where((l) => l.isNotEmpty)
          .toList();

      if (lines.isEmpty) continue;

      final mergedLines = <String>[];
      final current = StringBuffer();

      for (final line in lines) {
        final startsListItem = _bulletOrNumberedLine.hasMatch(line);

        if (current.isEmpty) {
          current.write(line);
        } else if (startsListItem) {
          // Keep bullet/numbered items as separate speakable lines.
          mergedLines.add(current.toString());
          current
            ..clear()
            ..write(line);
        } else {
          current
            ..write(' ')
            ..write(line);
        }
      }

      if (current.isNotEmpty) {
        mergedLines.add(current.toString());
      }

      cleanedParagraphs.add(mergedLines.join('\n\n'));
    }

    return cleanedParagraphs.join('\n\n');
  }
}
