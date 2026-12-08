import 'package:flutter/services.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/core/errors/app_exceptions.dart';

/// Represents a PDF opened from outside the app ("Open with" or "Share" menu).
class IncomingPdfIntent {
  const IncomingPdfIntent({
    required this.stagedFilePath,
    required this.displayName,
  });

  final String stagedFilePath;
  final String displayName;
}

/// Bridges Android MainActivity / iOS AppDelegate PDF open/share events into Dart.
class PdfIntentService {
  PdfIntentService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(AppConstants.pdfIntentMethodChannel),
        _eventChannel =
            eventChannel ?? const EventChannel(AppConstants.pdfIntentEventChannel);

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  /// Checks if the app was cold-started via a PDF "Open with" or "Share" intent.
  Future<IncomingPdfIntent?> getInitialPdfIntent() async {
    try {
      final result = await _methodChannel
          .invokeMapMethod<String, dynamic>('getInitialPdfIntent');
      if (result == null) return null;
      return _parsePayload(result);
    } on PlatformException catch (e) {
      throw PdfImportException(
        e.message ?? 'Could not open the shared PDF file.',
        cause: e,
      );
    }
  }

  /// Emits incoming PDFs when the app is already running (warm start via onNewIntent).
  Stream<IncomingPdfIntent> get incomingPdfStream {
    return _eventChannel.receiveBroadcastStream().map((dynamic event) {
      if (event is Map) {
        return _parsePayload(Map<String, dynamic>.from(event));
      }
      throw const PdfImportException('Received malformed PDF intent payload.');
    });
  }

  IncomingPdfIntent _parsePayload(Map<String, dynamic> map) {
    final path = map['path'] as String?;
    final displayName = map['displayName'] as String? ?? 'Document.pdf';
    if (path == null || path.isEmpty) {
      throw const PdfImportException('Incoming PDF path was empty.');
    }
    return IncomingPdfIntent(
      stagedFilePath: path,
      displayName: displayName,
    );
  }
}
