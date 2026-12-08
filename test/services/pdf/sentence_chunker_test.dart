import 'package:flutter_test/flutter_test.dart';
import 'package:speakify/services/pdf/sentence_chunker.dart';

void main() {
  const chunker = SentenceChunker();

  group('SentenceChunker', () {
    test('splits normal paragraphs into sentences', () {
      const text = 'Hello world. This is Speakify! Does it work? Yes, it does.';
      final chunks = chunker.chunk(text);

      expect(chunks.map((c) => c.text).toList(), <String>[
        'Hello world.',
        'This is Speakify!',
        'Does it work?',
        'Yes, it does.',
      ]);
    });

    test('does not split on common abbreviations or decimals', () {
      const text = 'Dr. Smith measured 3.14 liters in Fig. 2, e.g. water. Next sentence.';
      final chunks = chunker.chunk(text);

      expect(chunks.length, 2);
      expect(chunks[0].text, 'Dr. Smith measured 3.14 liters in Fig. 2, e.g. water.');
      expect(chunks[1].text, 'Next sentence.');
    });

    test('sub-splits oversized sentences strictly below maxChunkLength', () {
      final longSentence = List<String>.filled(40, 'reading long pdfs smoothly').join(', ');
      final chunks = chunker.chunk(longSentence, maxChunkLength: 120);

      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.text.length, lessThanOrEqualTo(120));
      }
    });

    test('returns empty list for blank or whitespace-only pages', () {
      expect(chunker.chunk('   \n\n\t  '), isEmpty);
    });
  });
}
