import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/core/constants/app_constants.dart';
import 'package:speakify/state/providers.dart';

/// Opens the Sleep Timer modal sheet (duration presets + "End of current page").
Future<void> showSleepTimerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const SleepTimerSheet(),
  );
}

class SleepTimerSheet extends ConsumerWidget {
  const SleepTimerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timerState = ref.watch(readerProvider.select((s) => s.sleepTimer));
    final notifier = ref.read(readerProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text('Sleep Timer', style: textTheme.titleLarge),
                if (timerState.isActive && timerState.badgeLabel != null)
                  Chip(
                    avatar: const Icon(Icons.bedtime_outlined, size: 16),
                    label: Text(
                      timerState.stopAtEndOfPage
                          ? 'End of page'
                          : '${timerState.badgeLabel} left',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AppConstants.sleepTimerPresetMinutes.map((mins) {
                return ActionChip(
                  avatar: const Icon(Icons.timer_outlined, size: 18),
                  label: Text('$mins min'),
                  onPressed: () {
                    notifier.startSleepTimer(Duration(minutes: mins));
                    Navigator.of(context).pop();
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () {
                notifier.setSleepTimerEndOfPage();
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.auto_stories_outlined),
              label: const Text('Pause at end of current page'),
            ),
            if (timerState.isActive) ...<Widget>[
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  foregroundColor: colorScheme.error,
                ),
                onPressed: () {
                  notifier.cancelSleepTimer();
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.timer_off_outlined),
                label: const Text('Cancel Sleep Timer'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
