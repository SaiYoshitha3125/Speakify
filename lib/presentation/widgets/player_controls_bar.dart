import 'package:flutter/material.dart';
import 'package:speakify/audio/sleep_timer_controller.dart';

/// Bottom transport bar: Play/Pause, Stop, Prev/Next sentence, Prev/Next page,
/// Voice/Speed/Pitch sheet launcher, and Sleep Timer button with live countdown badge.
class PlayerControlsBar extends StatelessWidget {
  const PlayerControlsBar({
    super.key,
    required this.isPlaying,
    required this.isLoading,
    required this.canGoPrevPage,
    required this.canGoNextPage,
    required this.speechSpeed,
    required this.sleepTimer,
    required this.onTogglePlayPause,
    required this.onStop,
    required this.onPreviousSentence,
    required this.onNextSentence,
    required this.onPreviousPage,
    required this.onNextPage,
    required this.onOpenVoiceSettings,
    required this.onOpenSleepTimer,
  });

  final bool isPlaying;
  final bool isLoading;
  final bool canGoPrevPage;
  final bool canGoNextPage;
  final double speechSpeed;
  final SleepTimerState sleepTimer;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onStop;
  final VoidCallback onPreviousSentence;
  final VoidCallback onNextSentence;
  final VoidCallback onPreviousPage;
  final VoidCallback onNextPage;
  final VoidCallback onOpenVoiceSettings;
  final VoidCallback onOpenSleepTimer;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final timerBadge = sleepTimer.badgeLabel;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: canGoPrevPage && !isLoading ? onPreviousPage : null,
                    icon: const Icon(Icons.first_page),
                  ),
                  IconButton(
                    tooltip: 'Previous sentence',
                    onPressed: !isLoading ? onPreviousSentence : null,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  FilledButton(
                    onPressed: isLoading ? null : onTogglePlayPause,
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(16),
                    ),
                    child: isLoading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                            size: 28,
                          ),
                  ),
                  IconButton(
                    tooltip: 'Next sentence',
                    onPressed: !isLoading ? onNextSentence : null,
                    icon: const Icon(Icons.skip_next),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: canGoNextPage && !isLoading ? onNextPage : null,
                    icon: const Icon(Icons.last_page),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  TextButton.icon(
                    onPressed: !isLoading ? onStop : null,
                    icon: const Icon(Icons.stop, size: 18),
                    label: const Text('Stop'),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      TextButton.icon(
                        onPressed: onOpenSleepTimer,
                        icon: Icon(
                          sleepTimer.isActive
                              ? Icons.bedtime
                              : Icons.bedtime_outlined,
                          size: 18,
                          color: sleepTimer.isActive ? colorScheme.primary : null,
                        ),
                        label: Text(timerBadge ?? 'Sleep'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: onOpenVoiceSettings,
                        icon: const Icon(Icons.tune, size: 18),
                        label: Text('${speechSpeed.toStringAsFixed(2)}x'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
