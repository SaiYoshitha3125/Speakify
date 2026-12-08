/// Normalized representation of an installed native TTS voice (Android / iOS).
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.locale,
  });

  final String name;
  final String locale;

  /// Base ISO-639 language code (e.g., "en" from "en-US" or "en_US").
  String get languageCode {
    final normalized = locale.replaceAll('_', '-');
    final parts = normalized.split('-');
    return parts.first.toLowerCase();
  }

  /// Normalized BCP-47 locale tag using hyphens (e.g., "en-US").
  String get normalizedLocale => locale.replaceAll('_', '-');

  /// Human-friendly label for voice picker lists.
  String get displayName {
    // Strip verbose Android engine prefixes like "en-us-x-sfg-local" into readable form.
    final cleaned = name.replaceAll('#', ' • ');
    return cleaned;
  }

  Map<String, String> toTtsMap() => <String, String>{
        'name': name,
        'locale': locale,
      };

  static TtsVoice? tryFromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString().trim();
    final locale = raw['locale']?.toString().trim();
    if (name == null || name.isEmpty || locale == null || locale.isEmpty) {
      return null;
    }
    return TtsVoice(name: name, locale: locale);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsVoice && other.name == name && other.locale == locale;

  @override
  int get hashCode => Object.hash(name, locale);
}
