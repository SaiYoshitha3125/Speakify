import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/services/pdf/layout_analyzer.dart';

/// On-device OCR fallback for scanned PDF pages with no embedded text layer.
/// Renders a single page via PDFium to a bounded-resolution temporary PNG,
/// recognizes text offline via Google ML Kit, and orders blocks through
/// [LayoutAnalyzer] so multi-column scans still read in natural column order.
class OcrService {
  OcrService({
    LayoutAnalyzer? layoutAnalyzer,
    TextRecognitionScript script = TextRecognitionScript.latin,
  })  : _layoutAnalyzer = layoutAnalyzer ?? const LayoutAnalyzer(),
        _script = script;

  final LayoutAnalyzer _layoutAnalyzer;
  final TextRecognitionScript _script;

  TextRecognizer? _recognizer;

  // Cap rendered dimension to keep memory low on mid-range phones while giving
  // ML Kit crisp ~200 DPI glyph detail.
  static const int _maxRenderDimensionPx = 2200;
  static const double _targetScale = 2.5;

  TextRecognizer get _activeRecognizer =>
      _recognizer ??= TextRecognizer(script: _script);

  /// Runs on-device OCR on a single [PdfPage].
  Future<String> recognizePage(
    PdfPage page, {
    bool skipHeadersFooters = false,
  }) async {
    final targetW = (page.width * _targetScale).round();
    final targetH = (page.height * _targetScale).round();
    final longest = math.max(targetW, targetH);
    final downscale =
        longest > _maxRenderDimensionPx ? _maxRenderDimensionPx / longest : 1.0;

    final renderW = math.max(1, (targetW * downscale).round());
    final renderH = math.max(1, (targetH * downscale).round());

    PdfImage? pdfImage;
    ui.Image? uiImage;
    File? tempPng;

    try {
      pdfImage = await page.render(
        fullWidth: renderW.toDouble(),
        fullHeight: renderH.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (pdfImage == null) {
        throw const PdfCorruptException('Could not render PDF page for OCR.');
      }

      uiImage = await pdfImage.createImage();
      final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw const PdfCorruptException('Could not encode rendered page image.');
      }

      final tempDir = await getTemporaryDirectory();
      tempPng = File(
        p.join(
          tempDir.path,
          'speakify_ocr_${page.pageNumber}_${DateTime.now().microsecondsSinceEpoch}.png',
        ),
      );
      await tempPng.writeAsBytes(
        byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
        flush: true,
      );

      final inputImage = InputImage.fromFilePath(tempPng.path);
      final recognized = await _activeRecognizer.processImage(inputImage);
      if (recognized.text.trim().isEmpty) {
        return '';
      }

      // Convert ML Kit top-left pixel rects into PDF bottom-left coordinates so
      // LayoutAnalyzer handles multi-column scans & header/footer skipping identically.
      final imageHeight = renderH.toDouble();
      final blocks = <LayoutBlock>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final box = line.boundingBox;
          blocks.add(
            LayoutBlock(
              text: line.text,
              left: box.left,
              right: box.right,
              top: imageHeight - box.top,
              bottom: imageHeight - box.bottom,
            ),
          );
        }
      }

      return _layoutAnalyzer.reconstructReadingOrder(
        blocks: blocks,
        pageWidth: renderW.toDouble(),
        pageHeight: imageHeight,
        skipHeadersFooters: skipHeadersFooters,
      );
    } catch (e) {
      if (e is AppException) rethrow;
      throw PdfCorruptException('On-device OCR failed on this page.', e);
    } finally {
      // Immediately release native bitmap memory & delete temp PNG file.
      uiImage?.dispose();
      pdfImage?.dispose();
      if (tempPng != null) {
        try {
          if (await tempPng.exists()) {
            await tempPng.delete();
          }
        } catch (_) {}
      }
    }
  }

  Future<void> dispose() async {
    final recognizer = _recognizer;
    _recognizer = null;
    if (recognizer != null) {
      await recognizer.close();
    }
  }
}
