import 'dart:io';
import 'package:flutter/services.dart';
import '../logging/logger.dart';

class BackgroundServiceManager {
  BackgroundServiceManager._internal();
  static final BackgroundServiceManager instance = BackgroundServiceManager._internal();

  static const _channel = MethodChannel('com.mira.sync.mira_sync_lite/background');

  /// Starts persistent foreground background service (Android only)
  Future<void> startService() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('startBackgroundService');
      AppLogger.instance.info('BackgroundServiceManager', 'Foreground service start triggered successfully.');
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to start foreground service: $e');
    }
  }

  /// Stops persistent foreground background service (Android only)
  Future<void> stopService() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopBackgroundService');
      AppLogger.instance.info('BackgroundServiceManager', 'Foreground service stop triggered successfully.');
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to stop foreground service: $e');
    }
  }

  /// Checks if battery optimization whitelist exclusion is active (Android only)
  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      final bool? result = await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return result ?? false;
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to query battery whitelisting state: $e');
      return true;
    }
  }

  /// Launches platform intent request battery optimization whitelisting prompt (Android only)
  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      AppLogger.instance.info('BackgroundServiceManager', 'Requested battery optimization exemption.');
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to launch battery whitelisting request intent: $e');
    }
  }

  /// Checks if background clipboard accessibility service is active (Android only)
  Future<bool> isAccessibilityServiceEnabled() async {
    if (!Platform.isAndroid) return true;
    try {
      final bool? result = await _channel.invokeMethod<bool>('isAccessibilityServiceEnabled');
      return result ?? false;
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to query accessibility state: $e');
      return false;
    }
  }

  /// Opens the system Accessibility settings (Android only)
  Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAccessibilitySettings');
      AppLogger.instance.info('BackgroundServiceManager', 'Opened system accessibility settings.');
    } catch (e) {
      AppLogger.instance.error('BackgroundServiceManager', 'Failed to launch accessibility settings: $e');
    }
  }
}
