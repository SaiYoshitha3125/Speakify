/// Base typed exception with a user-facing message and optional diagnostic cause.
sealed class AppException implements Exception {
  const AppException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message${cause != null ? ' ($cause)' : ''}';
}

/// Thrown when a PDF is encrypted and either no password was supplied or the
/// user dismissed the password prompt.
final class PdfPasswordRequiredException extends AppException {
  const PdfPasswordRequiredException([
    super.message = 'This PDF is password-protected and could not be unlocked.',
    Object? cause,
  ]) : super(cause: cause);
}

/// Thrown when a file is missing, empty, not a valid PDF, or damaged beyond repair.
final class PdfCorruptException extends AppException {
  const PdfCorruptException([
    super.message = 'This file appears to be corrupted or is not a readable PDF.',
    Object? cause,
  ]) : super(cause: cause);
}

/// Thrown when copying or staging a PDF from the file picker or share intent fails.
final class PdfImportException extends AppException {
  const PdfImportException(super.message, {super.cause});
}

/// Thrown when the native TTS engine fails to initialize or speak.
final class TtsEngineException extends AppException {
  const TtsEngineException(super.message, {super.cause});
}
