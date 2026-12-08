import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:speakify/core/errors/app_exceptions.dart';

/// Result of importing a PDF into app-private storage.
class ImportedPdfFile {
  const ImportedPdfFile({
    required this.contentHash,
    required this.privatePath,
    required this.displayTitle,
  });

  final String contentHash;
  final String privatePath;
  final String displayTitle;
}

/// Handles picking PDFs via the OS file picker (SAF / UIDocumentPicker) and
/// copying external files into app-private storage using streaming I/O.
class DocumentImporter {
  /// Opens the system file picker restricted to PDF files.
  /// Returns null if the user cancels the picker.
  Future<ImportedPdfFile?> pickPdfFromDevice() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const <String>['pdf'],
    );

    if (picked == null) {
      return null;
    }

    final path = picked.path;
    if (path != null && path.isNotEmpty) {
      return importFromPath(
        path,
        displayName: picked.name,
        deleteSourceAfterCopy: false,
      );
    }

    // Fallback for cloud/SAF providers that expose a byte stream without a direct path.
    final tempDir = await getTemporaryDirectory();
    final staged = File(
      p.join(
        tempDir.path,
        'picked_${DateTime.now().microsecondsSinceEpoch}.pdf',
      ),
    );
    final sink = staged.openWrite();
    try {
      await sink.addStream(picked.readAsByteStream());
      await sink.flush();
    } catch (e) {
      await sink.close();
      await _safeDelete(staged);
      throw PdfImportException(
        'Could not read the selected PDF stream from the device.',
        cause: e,
      );
    }
    await sink.close();

    return importFromPath(
      staged.path,
      displayName: picked.name,
      deleteSourceAfterCopy: true,
    );
  }

  /// Validates the PDF header, computes a streaming SHA-256 hash, and ensures a
  /// durable private copy exists under `<appDocs>/pdfs/<hash>.pdf`.
  Future<ImportedPdfFile> importFromPath(
    String sourcePath, {
    String? displayName,
    bool deleteSourceAfterCopy = false,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw const PdfCorruptException('The selected PDF file no longer exists.');
    }

    final fileLength = await sourceFile.length();
    if (fileLength == 0) {
      throw const PdfCorruptException('The selected PDF file is empty (0 bytes).');
    }

    // Fast signature check before copying: valid PDFs contain "%PDF-" within the first 1024 bytes.
    final isValidHeader = await _hasPdfMagicHeader(sourceFile);
    if (!isValidHeader) {
      if (deleteSourceAfterCopy) {
        await _safeDelete(sourceFile);
      }
      throw const PdfCorruptException(
        'This file does not appear to be a valid PDF document.',
      );
    }

    // Stream-hash the file so even a 300 MB PDF uses constant memory.
    final digest = await sha256.bind(sourceFile.openRead()).first;
    final contentHash = digest.toString();

    final docsDir = await getApplicationDocumentsDirectory();
    final pdfsDir = Directory(p.join(docsDir.path, 'pdfs'));
    if (!await pdfsDir.exists()) {
      await pdfsDir.create(recursive: true);
    }

    final privatePath = p.join(pdfsDir.path, '$contentHash.pdf');
    final targetFile = File(privatePath);

    // Deduplicate: if this exact PDF was already imported, reuse the private copy.
    if (!await targetFile.exists()) {
      await _copyStreaming(sourceFile, targetFile);
    }

    if (deleteSourceAfterCopy && sourceFile.path != targetFile.path) {
      await _safeDelete(sourceFile);
    }

    final rawName = displayName ?? p.basename(sourcePath);
    final cleanTitle = _formatDisplayTitle(rawName);

    return ImportedPdfFile(
      contentHash: contentHash,
      privatePath: privatePath,
      displayTitle: cleanTitle,
    );
  }

  Future<bool> _hasPdfMagicHeader(File file) async {
    final raf = await file.open(mode: FileMode.read);
    try {
      final headerBytes = await raf.read(1024);
      // "%PDF-" in ASCII = [0x25, 0x50, 0x44, 0x46, 0x2D]
      const signature = <int>[0x25, 0x50, 0x44, 0x46, 0x2D];
      for (var i = 0; i <= headerBytes.length - signature.length; i++) {
        var match = true;
        for (var j = 0; j < signature.length; j++) {
          if (headerBytes[i + j] != signature[j]) {
            match = false;
            break;
          }
        }
        if (match) return true;
      }
      return false;
    } finally {
      await raf.close();
    }
  }

  Future<void> _copyStreaming(File source, File destination) async {
    final tempFile = File('${destination.path}.tmp');
    final sink = tempFile.openWrite();
    try {
      await sink.addStream(source.openRead());
      await sink.flush();
    } catch (e) {
      await sink.close();
      await _safeDelete(tempFile);
      throw PdfImportException('Failed to copy PDF into app storage.', cause: e);
    }
    await sink.close();
    await tempFile.rename(destination.path);
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort staging cleanup; never fail user flow on temp file cleanup.
    }
  }

  String _formatDisplayTitle(String fileName) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return 'Untitled PDF';
    if (trimmed.toLowerCase().endsWith('.pdf')) {
      final withoutExt = trimmed.substring(0, trimmed.length - 4).trim();
      return withoutExt.isEmpty ? 'Untitled PDF' : withoutExt;
    }
    return trimmed;
  }
}
