import 'dart:io';

import 'package:flutter/services.dart';
import 'package:speakify/core/constants/app_constants.dart';

/// Bridges Android system actions (notification permission, battery optimization
/// settings, and TTS voice installer) into Dart with safe iOS fallbacks.
class SystemActionsService {
  SystemActionsService({MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel(AppConstants.systemActionsMethodChannel);

  final MethodChannel _channel;

  /// Returns true if Android will not throttle Speakify's background service,
  /// or always true on iOS (which uses UIBackgroundModes instead).
  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return result ?? true;
    } on PlatformException {
      return true;
    }
  }

  /// Opens Android's Battery Optimization Settings screen so the user can exempt
  /// Speakify on OEMs that aggressively kill background audio services.
  Future<bool> openBatteryOptimizationSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'openBatteryOptimizationSettings',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Requests Android 13+ POST_NOTIFICATIONS permission so the lock-screen and
  /// notification-shade media controls can appear.
  Future<bool> requestNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Launches Android's built-in TTS voice data installer (or TTS settings fallback).
  Future<bool> openTtsDataInstaller() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('openTtsDataInstaller');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }
}
