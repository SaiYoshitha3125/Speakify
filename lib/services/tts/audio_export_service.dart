import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speakify/core/errors/app_exceptions.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/services/tts/tts_service.dart';

/// Synthesizes the active PDF page to an offline audio file using the native
/// TTS engine and opens the OS share sheet so the user can save or share it.
class AudioExportService {
  AudioExportService({required TtsService ttsService}) : _tts = ttsService;

  final TtsService _tts;

  /// Exports [page] of [documentTitle] to an audio file and invokes the system
  /// share sheet. Returns the exported file path on success.
  Future<String> exportAndSharePage({
    required String documentTitle,
    required PageContent page,
  }) async {
    if (page.chunks.isEmpty) {
      throw const TtsEngineException(
        'There is no text on this page to export as audio.',
      );
    }

    final tempDir = await getTemporaryDirectory();
    final exportDir = Directory(p.join(tempDir.path, 'audio_exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }

    final safeBase = documentTitle
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final ext = Platform.isIOS ? 'caf' : 'wav';
    final finalPath = p.join(
      exportDir.path,
      '${safeBase}_page_${page.pageIndex + 1}.$ext',
    );

    // Pause live playback so the native TTS engine is free for file synthesis.
    await _tts.stop();

    final segments = _packIntoEngineSizedSegments(
      page.chunks.map((c) => c.text).toList(),
      maxLength: _tts.engineMaxInputLength,
    );

    if (segments.length == 1 || Platform.isIOS) {
      // Single segment (or iOS .caf): synthesize directly to final file.
      final textToSynth = Platform.isIOS
          ? segments.join(' ')
          : segments.first;
      await _tts.synthesizeToFile(text: textToSynth, outputFilePath: finalPath);
      await _waitForNonEmptyFile(finalPath);
    } else {
      // Multi-segment Android export: synthesize each part safely under the
      // engine's max character ceiling, then merge PCM frames into one valid WAV.
      final partFiles = <File>[];
      try {
        for (var i = 0; i < segments.length; i++) {
          final partPath = p.join(exportDir.path, 'part_${i}_$safeBase.wav');
          await _tts.synthesizeToFile(
            text: segments[i],
            outputFilePath: partPath,
          );
          await _waitForNonEmptyFile(partPath);
          partFiles.add(File(partPath));
        }
        await _concatenateWavFiles(partFiles, File(finalPath));
      } finally {
        for (final part in partFiles) {
          try {
            if (await part.exists()) await part.delete();
          } catch (_) {}
        }
      }
    }

    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(finalPath)],
        title: '$documentTitle — Page ${page.pageIndex + 1}',
        text: 'Audio exported from Speakify ($documentTitle, Page ${page.pageIndex + 1})',
      ),
    );

    return finalPath;
  }

  List<String> _packIntoEngineSizedSegments(
    List<String> chunks, {
    required int maxLength,
  }) {
    final segments = <String>[];
    final current = StringBuffer();

    for (final chunk in chunks) {
      if (current.isNotEmpty && current.length + 1 + chunk.length > maxLength) {
        segments.add(current.toString());
        current.clear();
      }
      if (current.isNotEmpty) current.write(' ');
      current.write(chunk);
    }

    if (current.isNotEmpty) {
      segments.add(current.toString());
    }
    return segments;
  }

  /// Android's synthesizeToFile returns once queued; wait briefly for file flush.
  Future<void> _waitForNonEmptyFile(String path) async {
    final file = File(path);
    for (var attempt = 0; attempt < 40; attempt++) {
      if (await file.exists() && await file.length() > 44) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (!await file.exists() || await file.length() == 0) {
      throw const TtsEngineException(
        'Audio synthesis timed out before producing an output file.',
      );
    }
  }

  /// Merges multiple RIFF/PCM WAV files (identical TTS engine sample rate/format)
  /// into a single valid WAV file with updated RIFF and `data` chunk byte sizes.
  Future<void> _concatenateWavFiles(List<File> inputs, File output) async {
    final firstBytes = await inputs.first.readAsBytes();
    final firstDataOffset = _findDataPayloadOffset(firstBytes);
    if (firstDataOffset == null) {
      // Fallback: copy first file untouched if engine produced non-standard header.
      await output.writeAsBytes(firstBytes, flush: true);
      return;
    }

    final header = Uint8List.fromList(firstBytes.sublist(0, firstDataOffset));
    final pcmChunks = <Uint8List>[firstBytes.sublist(firstDataOffset)];

    for (var i = 1; i < inputs.length; i++) {
      final bytes = await inputs[i].readAsBytes();
      final dataOffset = _findDataPayloadOffset(bytes);
      if (dataOffset != null && dataOffset < bytes.length) {
        pcmChunks.add(bytes.sublist(dataOffset));
      }
    }

    var totalPcmBytes = 0;
    for (final chunk in pcmChunks) {
      totalPcmBytes += chunk.length;
    }

    // Update RIFF chunk size (bytes 4..7) and `data` subchunk size (last 4 header bytes).
    final headerData = ByteData.sublistView(header);
    headerData.setUint32(4, (header.length - 8) + totalPcmBytes, Endian.little);
    headerData.setUint32(header.length - 4, totalPcmBytes, Endian.little);

    final sink = output.openWrite();
    try {
      sink.add(header);
      for (final chunk in pcmChunks) {
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// Locates the start byte index immediately after the 8-byte `"data" + uint32 size` header.
  int? _findDataPayloadOffset(Uint8List bytes) {
    if (bytes.length < 44) return null;
    // Scan from byte 12 (after "RIFF....WAVE") through subchunks for "data".
    var offset = 12;
    final view = ByteData.sublistView(bytes);
    while (offset + 8 <= bytes.length) {
      final isData = bytes[offset] == 0x64 && // 'd'
          bytes[offset + 1] == 0x61 && // 'a'
          bytes[offset + 2] == 0x74 && // 't'
          bytes[offset + 3] == 0x61; // 'a'
      final chunkSize = view.getUint32(offset + 4, Endian.little);
      if (isData) {
        return offset + 8;
      }
      offset += 8 + chunkSize;
      if (chunkSize.isOdd) offset++; // RIFF word alignment
    }
    return null;
  }
}
