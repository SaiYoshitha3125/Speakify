import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/state/providers.dart';

/// Non-intrusive Android banner warning when battery optimization is enabled
/// for Speakify, helping prevent aggressive OEMs from killing background speech.
/// Automatically re-checks status when the user returns from System Settings.
class BatteryOptimizationBanner extends ConsumerStatefulWidget {
  const BatteryOptimizationBanner({super.key});

  @override
  ConsumerState<BatteryOptimizationBanner> createState() =>
      _BatteryOptimizationBannerState();
}

class _BatteryOptimizationBannerState
    extends ConsumerState<BatteryOptimizationBanner>
    with WidgetsBindingObserver {
  bool _isOptimized = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_checkStatus());
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkStatus());
    }
  }

  Future<void> _checkStatus() async {
    final ignoring = await ref
        .read(systemActionsServiceProvider)
        .isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() {
      _isOptimized = !ignoring;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid || !_isOptimized || _dismissed) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Card(
        color: colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.battery_alert_rounded,
                    color: colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Keep background reading uninterrupted',
                      style: textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _dismissed = true),
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Android battery optimization may pause speech when your screen turns off. Set Speakify to "Unrestricted" in battery settings.',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: () {
                    unawaited(
                      ref
                          .read(systemActionsServiceProvider)
                          .openBatteryOptimizationSettings(),
                    );
                  },
                  child: const Text('Battery Settings'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
