import 'dart:async';

import 'package:audio_session/audio_session.dart';

/// Callbacks invoked by [AudioFocusManager] when the OS interrupts or restores audio.
class AudioFocusCallbacks {
  const AudioFocusCallbacks({
    required this.onPauseForInterruption,
    required this.onResumeAfterInterruption,
    required this.onDuckBegin,
    required this.onDuckEnd,
    required this.onBecomingNoisy,
  });

  /// Phone call arrived or another media app (e.g. YouTube/Spotify) took focus.
  final Future<void> Function() onPauseForInterruption;

  /// Transient interruption (such as a phone call) ended; caller resumes only
  /// if it was playing when the interruption started.
  final Future<void> Function() onResumeAfterInterruption;

  /// Another app requested temporary ducking (e.g. Google Maps turn-by-turn).
  final Future<void> Function() onDuckBegin;

  /// Transient ducking ended; restore normal TTS volume.
  final Future<void> Function() onDuckEnd;

  /// Headphones unplugged or Bluetooth headset disconnected: pause immediately
  /// so audio does not unexpectedly blast out of the phone speaker.
  final Future<void> Function() onBecomingNoisy;
}

/// Configures Android AudioFocus (`USAGE_MEDIA` + `CONTENT_TYPE_SPEECH`) and
/// iOS `AVAudioSession` (`playback` + `spokenAudio`), routing interruptions and
/// headphone-unplug events cleanly to [SpeechAudioHandler].
class AudioFocusManager {
  AudioSession? _session;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  bool _isInitialized = false;

  Future<void> initialize(AudioFocusCallbacks callbacks) async {
    if (_isInitialized) return;

    final session = await AudioSession.instance;
    await session.configure(
      const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.allowBluetooth,
        avAudioSessionMode: AVAudioSessionMode.spokenAudio,
        avAudioSessionRouteSharingPolicy:
            AVAudioSessionRouteSharingPolicy.defaultPolicy,
        avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.speech,
          flags: AndroidAudioFlags.none,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: false,
      ),
    );

    _interruptionSub = session.interruptionEventStream.listen((event) {
      if (event.begin) {
        switch (event.type) {
          case AudioInterruptionType.duck:
            unawaited(callbacks.onDuckBegin());
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            unawaited(callbacks.onPauseForInterruption());
        }
      } else {
        switch (event.type) {
          case AudioInterruptionType.duck:
            unawaited(callbacks.onDuckEnd());
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            unawaited(callbacks.onResumeAfterInterruption());
        }
      }
    });

    _noisySub = session.becomingNoisyEventStream.listen((_) {
      unawaited(callbacks.onBecomingNoisy());
    });

    _session = session;
    _isInitialized = true;
  }

  /// Requests OS audio focus right before speaking. Returns false if the OS
  /// denied focus (for example, during an active phone call).
  Future<bool> requestFocus() async {
    final session = _session;
    if (session == null) return true;
    return session.setActive(true);
  }

  /// Releases OS audio focus when playback stops completely so previous media
  /// apps can resume.
  Future<void> abandonFocus() async {
    final session = _session;
    if (session == null) return;
    await session.setActive(false);
  }

  Future<void> dispose() async {
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    await abandonFocus();
    _isInitialized = false;
  }
}
