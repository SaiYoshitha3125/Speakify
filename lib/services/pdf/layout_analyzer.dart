import 'dart:math' as math;

/// Platform-agnostic positioned text fragment in PDF page coordinates
/// (origin at bottom-left, Y increases upward so [top] > [bottom]).
class LayoutBlock {
  const LayoutBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => (right - left).abs();
  double get height => (top - bottom).abs();
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;
}

/// Reconstructs natural reading order from positioned PDF fragments:
///  1. Optionally strips running headers, footers, and standalone page numbers.
///  2. Detects multi-column bands (e.g., 2-column academic papers or newsletters)
///     and reads each column top-to-bottom before moving to the next column.
///  3. Preserves paragraph breaks based on vertical line spacing.
class LayoutAnalyzer {
  const LayoutAnalyzer();

  static final RegExp _pageNumberPattern = RegExp(
    r'^([-–—\s]*\d{1,5}[-–—\s]*|page\s+\d+(\s*(of|/)\s*\d+)?|\d+\s*/\s*\d+)$',
    caseSensitive: false,
  );

  /// Converts positioned [blocks] on a page of size [pageWidth] x [pageHeight]
  /// into ordered text with `\n` between lines and `\n\n` between paragraphs.
  String reconstructReadingOrder({
    required List<LayoutBlock> blocks,
    required double pageWidth,
    required double pageHeight,
    bool skipHeadersFooters = false,
  }) {
    if (blocks.isEmpty) return '';

    final usable = blocks
        .where((b) => b.text.trim().isNotEmpty)
        .where(
          (b) => !skipHeadersFooters || !_isHeaderOrFooter(b, pageHeight),
        )
        .toList();

    if (usable.isEmpty) return '';

    // Separate full-width spanning elements (titles, wide captions, wide headers)
    // from column-scoped fragments so multi-column bands can be sorted cleanly.
    final fullWidthThreshold = pageWidth * 0.62;
    final sortedByY = List<LayoutBlock>.from(usable)
      ..sort((a, b) {
        final yCmp = b.top.compareTo(a.top);
        if (yCmp != 0) return yCmp;
        return a.left.compareTo(b.left);
      });

    // Partition into horizontal bands separated by full-width elements.
    final bands = <List<LayoutBlock>>[];
    var currentBand = <LayoutBlock>[];

    for (final block in sortedByY) {
      final isWideSpan = block.width >= fullWidthThreshold;
      if (isWideSpan) {
        if (currentBand.isNotEmpty) {
          bands.add(currentBand);
          currentBand = <LayoutBlock>[];
        }
        bands.add(<LayoutBlock>[block]);
      } else {
        currentBand.add(block);
      }
    }
    if (currentBand.isNotEmpty) {
      bands.add(currentBand);
    }

    final outputSections = <String>[];
    for (final band in bands) {
      final ordered = _orderBand(band, pageWidth: pageWidth);
      if (ordered.isNotEmpty) {
        outputSections.add(ordered);
      }
    }

    return outputSections.join('\n\n');
  }

  bool _isHeaderOrFooter(LayoutBlock block, double pageHeight) {
    if (pageHeight <= 0) return false;
    final inTopMargin = block.bottom >= pageHeight * 0.915;
    final inBottomMargin = block.top <= pageHeight * 0.085;
    if (inTopMargin || inBottomMargin) return true;

    // Slightly wider margin check specifically for isolated page numbers.
    final nearEdge =
        block.bottom >= pageHeight * 0.87 || block.top <= pageHeight * 0.13;
    if (nearEdge && _pageNumberPattern.hasMatch(block.text.trim())) {
      return true;
    }
    return false;
  }

  /// Checks whether [band] splits cleanly across a vertical whitespace gutter
  /// (2+ columns). If so, reads each column top-to-bottom recursively.
  String _orderBand(List<LayoutBlock> band, {required double pageWidth}) {
    if (band.length <= 1) {
      return band.isEmpty ? '' : band.first.text.trim();
    }

    final gutterX = _findVerticalGutter(band, pageWidth: pageWidth);
    if (gutterX != null) {
      final leftCol = <LayoutBlock>[];
      final rightCol = <LayoutBlock>[];

      for (final block in band) {
        if (block.centerX < gutterX) {
          leftCol.add(block);
        } else {
          rightCol.add(block);
        }
      }

      if (leftCol.isNotEmpty && rightCol.isNotEmpty) {
        final leftText = _orderBand(leftCol, pageWidth: pageWidth);
        final rightText = _orderBand(rightCol, pageWidth: pageWidth);
        return <String>[leftText, rightText]
            .where((s) => s.isNotEmpty)
            .join('\n\n');
      }
    }

    return _assembleSingleColumn(band);
  }

  /// Finds an X-coordinate inside the central region of [band] that no block
  /// crosses and that has meaningful horizontal whitespace on both sides.
  double? _findVerticalGutter(
    List<LayoutBlock> band, {
    required double pageWidth,
  }) {
    if (band.length < 4 || pageWidth <= 0) return null;

    // Require vertical overlap across left/right sides (otherwise a short
    // indented paragraph below another block could look like a gutter).
    final minX = band.map((b) => b.left).reduce(math.min);
    final maxX = band.map((b) => b.right).reduce(math.max);
    final span = maxX - minX;
    if (span < pageWidth * 0.45) return null;

    // Project block X-intervals [left, right] and merge overlapping intervals.
    final intervals = band
        .map((b) => (left: b.left, right: b.right))
        .toList()
      ..sort((a, b) => a.left.compareTo(b.left));

    final merged = <({double left, double right})>[];
    for (final interval in intervals) {
      if (merged.isEmpty || interval.left > merged.last.right) {
        merged.add(interval);
      } else {
        final last = merged.removeLast();
        merged.add((
          left: last.left,
          right: math.max(last.right, interval.right),
        ));
      }
    }

    if (merged.length < 2) return null;

    // Pick the widest horizontal gap inside the interior 20%..80% of the band.
    final minGutterWidth = math.max(10.0, pageWidth * 0.022);
    double? bestGutterX;
    var bestGapWidth = 0.0;

    for (var i = 0; i < merged.length - 1; i++) {
      final gapStart = merged[i].right;
      final gapEnd = merged[i + 1].left;
      final gapWidth = gapEnd - gapStart;
      final mid = (gapStart + gapEnd) / 2.0;

      final inInterior =
          mid >= minX + span * 0.22 && mid <= maxX - span * 0.22;
      if (inInterior && gapWidth >= minGutterWidth && gapWidth > bestGapWidth) {
        // Confirm both sides actually overlap vertically (true side-by-side columns).
        final leftBlocks = band.where((b) => b.centerX < mid).toList();
        final rightBlocks = band.where((b) => b.centerX >= mid).toList();
        if (leftBlocks.length >= 2 &&
            rightBlocks.length >= 2 &&
            _haveVerticalOverlap(leftBlocks, rightBlocks)) {
          bestGapWidth = gapWidth;
          bestGutterX = mid;
        }
      }
    }

    return bestGutterX;
  }

  bool _haveVerticalOverlap(
    List<LayoutBlock> left,
    List<LayoutBlock> right,
  ) {
    final leftTop = left.map((b) => b.top).reduce(math.max);
    final leftBottom = left.map((b) => b.bottom).reduce(math.min);
    final rightTop = right.map((b) => b.top).reduce(math.max);
    final rightBottom = right.map((b) => b.bottom).reduce(math.min);

    final overlap = math.min(leftTop, rightTop) - math.max(leftBottom, rightBottom);
    return overlap > 0;
  }

  /// Groups fragments within a single column into visual lines and joins them
  /// with `\n` (or `\n\n` across paragraph-sized vertical gaps).
  String _assembleSingleColumn(List<LayoutBlock> column) {
    final sorted = List<LayoutBlock>.from(column)
      ..sort((a, b) => b.centerY.compareTo(a.centerY));

    final lines = <List<LayoutBlock>>[];
    for (final block in sorted) {
      if (lines.isEmpty) {
        lines.add(<LayoutBlock>[block]);
        continue;
      }

      final currentLine = lines.last;
      final lineCenterY = currentLine
              .map((b) => b.centerY)
              .reduce((a, b) => a + b) /
          currentLine.length;
      final lineHeight = currentLine
          .map((b) => b.height)
          .reduce(math.max)
          .clamp(6.0, 48.0);

      if ((block.centerY - lineCenterY).abs() <= lineHeight * 0.55) {
        currentLine.add(block);
      } else {
        lines.add(<LayoutBlock>[block]);
      }
    }

    if (lines.isEmpty) return '';

    final lineHeights = lines
        .map((line) => line.map((b) => b.height).reduce(math.max))
        .toList();
    final avgLineHeight =
        (lineHeights.reduce((a, b) => a + b) / lineHeights.length)
            .clamp(8.0, 36.0);

    final buffer = StringBuffer();
    double? previousLineBottom;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i]..sort((a, b) => a.left.compareTo(b.left));
      final lineTop = line.map((b) => b.top).reduce(math.max);
      final lineBottom = line.map((b) => b.bottom).reduce(math.min);

      final lineText = _joinLineFragments(line);
      if (lineText.isEmpty) continue;

      if (buffer.isNotEmpty && previousLineBottom != null) {
        final verticalGap = previousLineBottom - lineTop;
        if (verticalGap > avgLineHeight * 0.85) {
          buffer.write('\n\n');
        } else {
          buffer.write('\n');
        }
      }

      buffer.write(lineText);
      previousLineBottom = lineBottom;
    }

    return buffer.toString();
  }

  String _joinLineFragments(List<LayoutBlock> line) {
    final buffer = StringBuffer();
    LayoutBlock? prev;

    for (final block in line) {
      final text = block.text;
      if (text.isEmpty) continue;

      if (prev != null) {
        final gap = block.left - prev.right;
        final needsSpace = gap > 1.5 &&
            !buffer.toString().endsWith(' ') &&
            !text.startsWith(' ');
        if (needsSpace) {
          buffer.write(' ');
        }
      }
      buffer.write(text);
      prev = block;
    }

    return buffer.toString().trim();
  }
}
