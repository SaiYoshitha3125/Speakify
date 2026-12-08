enum PlaybackStatus {
  idle,
  loadingPage,
  playing,
  paused,
  completed,
}

/// Snapshot of current playback and word progress emitted by the TTS / playback layer.
class SpeechProgress {
  const SpeechProgress({
    this.pageIndex = 0,
    this.chunkIndex = 0,
    this.wordStart,
    this.wordEnd,
    this.status = PlaybackStatus.idle,
  });

  final int pageIndex;
  final int chunkIndex;
  final int? wordStart;
  final int? wordEnd;
  final PlaybackStatus status;

  SpeechProgress copyWith({
    int? pageIndex,
    int? chunkIndex,
    int? wordStart,
    int? wordEnd,
    bool clearWordRange = false,
    PlaybackStatus? status,
  }) {
    return SpeechProgress(
      pageIndex: pageIndex ?? this.pageIndex,
      chunkIndex: chunkIndex ?? this.chunkIndex,
      wordStart: clearWordRange ? null : (wordStart ?? this.wordStart),
      wordEnd: clearWordRange ? null : (wordEnd ?? this.wordEnd),
      status: status ?? this.status,
    );
  }
}
