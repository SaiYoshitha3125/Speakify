import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/models/tts_voice.dart';

/// Persisted metadata and reading preferences for an imported PDF stored in SQLite.
class PdfDocumentRecord {
  const PdfDocumentRecord({
    required this.id,
    required this.title,
    required this.filePath,
    required this.pageCount,
    this.lastPageIndex = 0,
    this.lastSentenceIndex = 0,
    this.speechSpeed = AppConstants.defaultSpeechSpeed,
    this.speechPitch = AppConstants.defaultSpeechPitch,
    this.voiceName,
    this.voiceLocale,
    required this.lastOpenedAt,
  });

  /// SHA-256 content hash used to deduplicate re-opened or re-shared PDFs.
  final String id;
  final String title;
  final String filePath;
  final int pageCount;

  /// Zero-based index of the last read page.
  final int lastPageIndex;

  /// Zero-based index of the last read sentence chunk on [lastPageIndex].
  final int lastSentenceIndex;

  /// Per-document speed multiplier (0.5x to 3.0x).
  final double speechSpeed;

  /// Per-document TTS pitch (0.5 to 2.0).
  final double speechPitch;

  /// Per-document selected TTS voice (null = device default voice).
  final String? voiceName;
  final String? voiceLocale;

  final DateTime lastOpenedAt;

  TtsVoice? get selectedVoice {
    if (voiceName == null ||
        voiceName!.isEmpty ||
        voiceLocale == null ||
        voiceLocale!.isEmpty) {
      return null;
    }
    return TtsVoice(name: voiceName!, locale: voiceLocale!);
  }

  PdfDocumentRecord copyWith({
    String? title,
    String? filePath,
    int? pageCount,
    int? lastPageIndex,
    int? lastSentenceIndex,
    double? speechSpeed,
    double? speechPitch,
    String? voiceName,
    String? voiceLocale,
    bool clearVoice = false,
    DateTime? lastOpenedAt,
  }) {
    return PdfDocumentRecord(
      id: id,
      title: title ?? this.title,
      filePath: filePath ?? this.filePath,
      pageCount: pageCount ?? this.pageCount,
      lastPageIndex: lastPageIndex ?? this.lastPageIndex,
      lastSentenceIndex: lastSentenceIndex ?? this.lastSentenceIndex,
      speechSpeed: speechSpeed ?? this.speechSpeed,
      speechPitch: speechPitch ?? this.speechPitch,
      voiceName: clearVoice ? null : (voiceName ?? this.voiceName),
      voiceLocale: clearVoice ? null : (voiceLocale ?? this.voiceLocale),
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, Object?> toDbMap() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'file_path': filePath,
      'page_count': pageCount,
      'last_page_index': lastPageIndex,
      'last_sentence_index': lastSentenceIndex,
      'speech_speed': speechSpeed,
      'speech_pitch': speechPitch,
      'voice_name': voiceName,
      'voice_locale': voiceLocale,
      'last_opened_at': lastOpenedAt.millisecondsSinceEpoch,
    };
  }

  factory PdfDocumentRecord.fromDbMap(Map<String, Object?> map) {
    return PdfDocumentRecord(
      id: map['id']! as String,
      title: map['title']! as String,
      filePath: map['file_path']! as String,
      pageCount: map['page_count']! as int,
      lastPageIndex: (map['last_page_index'] as int?) ?? 0,
      lastSentenceIndex: (map['last_sentence_index'] as int?) ?? 0,
      speechSpeed:
          ((map['speech_speed'] as num?) ?? AppConstants.defaultSpeechSpeed)
              .toDouble(),
      speechPitch:
          ((map['speech_pitch'] as num?) ?? AppConstants.defaultSpeechPitch)
              .toDouble(),
      voiceName: map['voice_name'] as String?,
      voiceLocale: map['voice_locale'] as String?,
      lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['last_opened_at'] as int?) ?? 0,
      ),
    );
  }
}
