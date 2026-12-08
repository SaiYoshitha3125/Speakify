import 'package:flutter/material.dart';

/// Custom theme extension providing accessible, high-contrast colors for
/// synced sentence and active-word highlighting in both Light and Dark modes.
@immutable
class ReadingHighlightColors extends ThemeExtension<ReadingHighlightColors> {
  const ReadingHighlightColors({
    required this.activeSentenceBackground,
    required this.activeSentenceBorder,
    required this.activeWordBackground,
    required this.activeWordForeground,
  });

  final Color activeSentenceBackground;
  final Color activeSentenceBorder;
  final Color activeWordBackground;
  final Color activeWordForeground;

  @override
  ReadingHighlightColors copyWith({
    Color? activeSentenceBackground,
    Color? activeSentenceBorder,
    Color? activeWordBackground,
    Color? activeWordForeground,
  }) {
    return ReadingHighlightColors(
      activeSentenceBackground:
          activeSentenceBackground ?? this.activeSentenceBackground,
      activeSentenceBorder: activeSentenceBorder ?? this.activeSentenceBorder,
      activeWordBackground: activeWordBackground ?? this.activeWordBackground,
      activeWordForeground: activeWordForeground ?? this.activeWordForeground,
    );
  }

  @override
  ReadingHighlightColors lerp(
    covariant ThemeExtension<ReadingHighlightColors>? other,
    double t,
  ) {
    if (other is! ReadingHighlightColors) return this;
    return ReadingHighlightColors(
      activeSentenceBackground: Color.lerp(
        activeSentenceBackground,
        other.activeSentenceBackground,
        t,
      )!,
      activeSentenceBorder: Color.lerp(
        activeSentenceBorder,
        other.activeSentenceBorder,
        t,
      )!,
      activeWordBackground: Color.lerp(
        activeWordBackground,
        other.activeWordBackground,
        t,
      )!,
      activeWordForeground: Color.lerp(
        activeWordForeground,
        other.activeWordForeground,
        t,
      )!,
    );
  }
}

/// Material 3 Light and Dark theme definitions tuned for long-form reading legibility.
abstract final class AppTheme {
  static const Color _seedColor = Color(0xFF1A56DB);

  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[
        ReadingHighlightColors(
          activeSentenceBackground:
              colorScheme.primaryContainer.withValues(alpha: 0.55),
          activeSentenceBorder: colorScheme.primary.withValues(alpha: 0.45),
          activeWordBackground: const Color(0xFFFDE047), // crisp warm amber highlight
          activeWordForeground: const Color(0xFF111827),
        ),
      ],
    );
  }

  static ThemeData get darkTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0F131A),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: const Color(0xFF0F131A),
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF181E29),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[
        ReadingHighlightColors(
          activeSentenceBackground:
              colorScheme.primaryContainer.withValues(alpha: 0.42),
          activeSentenceBorder: colorScheme.primary.withValues(alpha: 0.65),
          activeWordBackground: const Color(0xFFFACC15),
          activeWordForeground: const Color(0xFF0B0F17),
        ),
      ],
    );
  }
}
