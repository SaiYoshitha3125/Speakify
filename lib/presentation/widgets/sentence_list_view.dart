import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speakify/core/theme/app_theme.dart';
import 'package:speakify/models/page_content.dart';
import 'package:speakify/models/speech_progress.dart';
import 'package:speakify/models/text_chunk.dart';

/// Displays all sentence chunks for the current page with:
///  - Live sentence-level container highlighting
///  - Live word-level RichText highlighting synced to TTS progress callbacks
///  - Tap any sentence to start reading from that point
///  - Smooth auto-scroll to the active sentence (with manual-scroll override & "Follow" pill)
class SentenceListView extends StatefulWidget {
  const SentenceListView({
    super.key,
    required this.page,
    required this.progress,
    required this.onSentenceTap,
  });

  final PageContent page;
  final SpeechProgress progress;
  final ValueChanged<int> onSentenceTap;

  @override
  State<SentenceListView> createState() => _SentenceListViewState();
}

class _SentenceListViewState extends State<SentenceListView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _chunkKeys = <int, GlobalKey>{};

  bool _userScrolledAway = false;
  bool _isProgrammaticScroll = false;

  @override
  void initState() {
    super.initState();
    _rebuildKeysForPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_scrollToActiveChunk(animate: false));
    });
  }

  @override
  void didUpdateWidget(covariant SentenceListView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final pageChanged = oldWidget.page.pageIndex != widget.page.pageIndex ||
        oldWidget.page.chunks.length != widget.page.chunks.length;
    final chunkChanged =
        oldWidget.progress.chunkIndex != widget.progress.chunkIndex;

    if (pageChanged) {
      _rebuildKeysForPage();
      _userScrolledAway = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_scrollToActiveChunk(animate: false));
      });
    } else if (chunkChanged && !_userScrolledAway) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_scrollToActiveChunk(animate: true));
      });
    }
  }

  void _rebuildKeysForPage() {
    _chunkKeys.clear();
    for (var i = 0; i < widget.page.chunks.length; i++) {
      _chunkKeys[i] = GlobalKey();
    }
  }

  Future<void> _scrollToActiveChunk({required bool animate}) async {
    if (!mounted) return;
    final key = _chunkKeys[widget.progress.chunkIndex];
    final targetContext = key?.currentContext;
    if (targetContext == null) return;

    _isProgrammaticScroll = true;
    try {
      await Scrollable.ensureVisible(
        targetContext,
        alignment: 0.30,
        duration: animate ? const Duration(milliseconds: 280) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    } finally {
      _isProgrammaticScroll = false;
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification && !_isProgrammaticScroll) {
      if (!_userScrolledAway && widget.progress.status == PlaybackStatus.playing) {
        setState(() => _userScrolledAway = true);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final highlightColors = Theme.of(context).extension<ReadingHighlightColors>();
    final isPlaying = widget.progress.status == PlaybackStatus.playing;

    return Stack(
      children: <Widget>[
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 72),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final chunk in widget.page.chunks)
                  _SentenceTile(
                    key: _chunkKeys[chunk.index],
                    chunk: chunk,
                    isActive: chunk.index == widget.progress.chunkIndex,
                    isPlaying: isPlaying,
                    wordStart: chunk.index == widget.progress.chunkIndex
                        ? widget.progress.wordStart
                        : null,
                    wordEnd: chunk.index == widget.progress.chunkIndex
                        ? widget.progress.wordEnd
                        : null,
                    highlightColors: highlightColors,
                    textStyle: textTheme.bodyLarge?.copyWith(height: 1.6),
                    colorScheme: colorScheme,
                    onTap: () {
                      setState(() => _userScrolledAway = false);
                      widget.onSentenceTap(chunk.index);
                    },
                  ),
              ],
            ),
          ),
        ),
        if (_userScrolledAway && isPlaying)
          Positioned(
            right: 16,
            bottom: 14,
            child: FloatingActionButton.extended(
              heroTag: 'follow_speech_fab',
              onPressed: () {
                setState(() => _userScrolledAway = false);
                unawaited(_scrollToActiveChunk(animate: true));
              },
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('Follow'),
            ),
          ),
      ],
    );
  }
}

class _SentenceTile extends StatelessWidget {
  const _SentenceTile({
    super.key,
    required this.chunk,
    required this.isActive,
    required this.isPlaying,
    required this.wordStart,
    required this.wordEnd,
    required this.highlightColors,
    required this.textStyle,
    required this.colorScheme,
    required this.onTap,
  });

  final TextChunk chunk;
  final bool isActive;
  final bool isPlaying;
  final int? wordStart;
  final int? wordEnd;
  final ReadingHighlightColors? highlightColors;
  final TextStyle? textStyle;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = isActive
        ? (highlightColors?.activeSentenceBackground ??
            colorScheme.primaryContainer.withValues(alpha: 0.5))
        : Colors.transparent;
    final borderColor = isActive
        ? (highlightColors?.activeSentenceBorder ?? colorScheme.primary)
        : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: borderColor, width: isActive ? 1 : 0),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: _buildHighlightedText(),
          ),
        ),
      ),
    );
  }

  Widget _buildHighlightedText() {
    final text = chunk.text;
    final baseStyle = (textStyle ?? const TextStyle(fontSize: 16)).copyWith(
      color: colorScheme.onSurface,
      fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
    );

    // Clamp native TTS word offsets strictly to valid string bounds so quirky
    // OEM TTS engines can never cause RangeError crashes.
    final start = wordStart;
    final end = wordEnd;
    if (!isActive || !isPlaying || start == null || end == null) {
      return Text(text, style: baseStyle);
    }

    final safeStart = start.clamp(0, text.length);
    final safeEnd = end.clamp(safeStart, text.length);
    if (safeStart >= safeEnd) {
      return Text(text, style: baseStyle);
    }

    final wordBg =
        highlightColors?.activeWordBackground ?? colorScheme.tertiaryContainer;
    final wordFg =
        highlightColors?.activeWordForeground ?? colorScheme.onTertiaryContainer;

    return RichText(
      text: TextSpan(
        style: baseStyle,
        children: <InlineSpan>[
          if (safeStart > 0) TextSpan(text: text.substring(0, safeStart)),
          TextSpan(
            text: text.substring(safeStart, safeEnd),
            style: baseStyle.copyWith(
              backgroundColor: wordBg,
              color: wordFg,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (safeEnd < text.length) TextSpan(text: text.substring(safeEnd)),
        ],
      ),
    );
  }
}
