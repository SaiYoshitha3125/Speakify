import 'package:flutter_test/flutter_test.dart';
import 'package:speakify/services/pdf/layout_analyzer.dart';

void main() {
  const analyzer = LayoutAnalyzer();

  group('LayoutAnalyzer', () {
    test('reads two-column layout column-by-column under a full-width title', () {
      // Standard US Letter PDF page: 612 x 792 pts (bottom-left origin)
      const blocks = <LayoutBlock>[
        // Full-width title near top
        LayoutBlock(text: 'Annual Research Paper', left: 60, right: 540, top: 710, bottom: 690),
        // Left column lines
        LayoutBlock(text: 'Left line one.', left: 60, right: 270, top: 650, bottom: 636),
        LayoutBlock(text: 'Left line two.', left: 60, right: 270, top: 630, bottom: 616),
        // Right column lines (vertically overlapping left column)
        LayoutBlock(text: 'Right line one.', left: 320, right: 540, top: 650, bottom: 636),
        LayoutBlock(text: 'Right line two.', left: 320, right: 540, top: 630, bottom: 616),
      ];

      final result = analyzer.reconstructReadingOrder(
        blocks: blocks,
        pageWidth: 612,
        pageHeight: 792,
      );

      final titleIdx = result.indexOf('Annual Research Paper');
      final left1Idx = result.indexOf('Left line one.');
      final left2Idx = result.indexOf('Left line two.');
      final right1Idx = result.indexOf('Right line one.');
      final right2Idx = result.indexOf('Right line two.');

      expect(titleIdx, lessThan(left1Idx));
      expect(left1Idx, lessThan(left2Idx));
      expect(left2Idx, lessThan(right1Idx));
      expect(right1Idx, lessThan(right2Idx));
    });

    test('strips running headers, footers, and standalone page numbers when enabled', () {
      const blocks = <LayoutBlock>[
        LayoutBlock(text: 'CHAPTER 3 — RUNNING HEADER', left: 60, right: 300, top: 770, bottom: 756),
        LayoutBlock(text: 'Main body sentence.', left: 60, right: 300, top: 500, bottom: 486),
        LayoutBlock(text: 'Page 14 of 80', left: 260, right: 350, top: 45, bottom: 32),
      ];

      final stripped = analyzer.reconstructReadingOrder(
        blocks: blocks,
        pageWidth: 612,
        pageHeight: 792,
        skipHeadersFooters: true,
      );

      expect(stripped, 'Main body sentence.');

      final kept = analyzer.reconstructReadingOrder(
        blocks: blocks,
        pageWidth: 612,
        pageHeight: 792,
        skipHeadersFooters: false,
      );

      expect(kept, contains('RUNNING HEADER'));
      expect(kept, contains('Page 14 of 80'));
    });
  });
}
