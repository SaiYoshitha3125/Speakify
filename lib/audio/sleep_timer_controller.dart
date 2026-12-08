import 'dart:async';

/// Snapshot of the active sleep timer displayed in player controls and timer sheet.
class SleepTimerState {
  const SleepTimerState({
    this.isActive = false,
    this.stopAtEndOfPage = false,
    this.remaining,
  });

  final bool isActive;
  final bool stopAtEndOfPage;
  final Duration? remaining;

  /// Compact badge label (e.g., "14:25" or "Page") for the transport bar.
  String? get badgeLabel {
    if (!isActive) return null;
    if (stopAtEndOfPage) return 'Page';
    final rem = remaining;
    if (rem == null) return null;
    final mins = rem.inMinutes;
    final secs = rem.inSeconds.remainder(60);
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }
}

/// Manages countdown and "end of current page" sleep timers.
/// Owned by [SpeechAudioHandler] so countdowns still pause playback when the
/// screen is off or the app is in the background.
class SleepTimerController {
  SleepTimerController({required this.onExpired});

  /// Invoked when a duration countdown reaches zero.
  final Future<void> Function() onExpired;

  final StreamController<SleepTimerState> _stateController =
      StreamController<SleepTimerState>.broadcast();

  Timer? _tickTimer;
  DateTime? _expiresAt;
  SleepTimerState _state = const SleepTimerState();

  SleepTimerState get currentState => _state;
  Stream<SleepTimerState> get stateStream => _stateController.stream;

  /// Starts a countdown timer for [duration]. Replaces any existing timer.
  void startCountdown(Duration duration) {
    if (duration <= Duration.zero) {
      cancel();
      return;
    }

    _tickTimer?.cancel();
    _expiresAt = DateTime.now().add(duration);
    _emit(
      SleepTimerState(
        isActive: true,
        stopAtEndOfPage: false,
        remaining: duration,
      ),
    );

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final target = _expiresAt;
      if (target == null) {
        cancel();
        return;
      }

      final left = target.difference(DateTime.now());
      if (left <= Duration.zero) {
        cancel();
        unawaited(onExpired());
      } else {
        _emit(
          SleepTimerState(
            isActive: true,
            stopAtEndOfPage: false,
            remaining: left,
          ),
        );
      }
    });
  }

  /// Configures playback to pause automatically when the current page finishes.
  void setStopAtEndOfPage() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _expiresAt = null;
    _emit(
      const SleepTimerState(
        isActive: true,
        stopAtEndOfPage: true,
      ),
    );
  }

  /// Called by [SpeechAudioHandler] at the end of a page; returns true if
  /// playback should pause now instead of turning the page.
  bool consumeEndOfPageStopIfActive() {
    if (_state.isActive && _state.stopAtEndOfPage) {
      cancel();
      return true;
    }
    return false;
  }

  void cancel() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _expiresAt = null;
    if (_state.isActive) {
      _emit(const SleepTimerState());
    }
  }

  void _emit(SleepTimerState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    _tickTimer?.cancel();
    await _stateController.close();
  }
}
