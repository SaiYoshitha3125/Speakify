import 'package:flutter_test/flutter_test.dart';
import 'package:speakify/services/pdf/text_cleaner.dart';

void main() {
  const cleaner = TextCleaner();

  group('TextCleaner', () {
    test('repairs hyphenated line breaks in lowercase words', () {
      const raw = 'Mobile speech synthe-\nsis works smoothly across docu-\nments.';
      final cleaned = cleaner.clean(raw, fixHyphenation: true);
      expect(cleaned, 'Mobile speech synthesis works smoothly across documents.');
    });

    test('preserves genuine hyphens before numbers like COVID-19', () {
      const raw = 'Report on COVID-\n19 vaccine trials.';
      final cleaned = cleaner.clean(raw, fixHyphenation: true);
      expect(cleaned, 'Report on COVID-19 vaccine trials.');
    });

    test('leaves hyphens intact when fixHyphenation is disabled', () {
      const raw = 'synthe-\nsis';
      final cleaned = cleaner.clean(raw, fixHyphenation: false);
      expect(cleaned, 'synthe- sis');
    });

    test('joins broken mid-paragraph lines while preserving paragraphs and bullets', () {
      const raw = 'First line of paragraph\ncontinues here.\n\n'
          '• First bullet item\n'
          '• Second bullet item';
      final cleaned = cleaner.clean(raw);
      expect(
        cleaned,
        'First line of paragraph continues here.\n\n'
        '• First bullet item\n\n'
        '• Second bullet item',
      );
    });
  });
}
