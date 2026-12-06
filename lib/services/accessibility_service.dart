import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge to MainActivity.kt (tap injection + screen-capture foreground service).
class AccessibilityService {
  static const channel = MethodChannel('com.syncd/accessibility');

  /// Injects a tap/swipe on the HOST's screen. Coordinates are normalized
  /// (0..1) in the host's current orientation; Kotlin converts them to real
  /// pixels. A tap is a gesture whose start == end.
  /// Returns false if the Accessibility Service is not running.
  static Future<bool> injectGesture({
    required double startX,
    required double startY,
    double? endX,
    double? endY,
    int durationMs = 60,
  }) async {
    try {
      final ok = await channel.invokeMethod<bool>('injectGesture', {
        'x1': startX,
        'y1': startY,
        'x2': endX ?? startX,
        'y2': endY ?? startY,
        'durationMs': durationMs,
      });
      return ok ?? false;
    } catch (e) {
      debugPrint('Error injecting gesture: $e');
      return false;
    }
  }

  /// Host only: puts invisible touch blockers over these normalized
  /// [left, top, right, bottom] regions so the host can't press guests'
  /// buttons. Pass an empty list to remove them.
  static Future<void> setBlockedRegions(List<List<double>> regions) async {
    try {
      await channel.invokeMethod('setBlockedRegions', {'regions': regions});
    } catch (e) {
      debugPrint('Error setting blocked regions: $e');
    }
  }

  /// Legacy pixel-based tap (kept for compatibility).
  static Future<void> performTap(double x, double y) async {
    try {
      await channel.invokeMethod('performTap', {'x': x, 'y': y});
    } catch (e) {
      debugPrint('Error performing tap: $e');
    }
  }

  static Future<void> requestAccessibilityPermission() async {
    try {
      await channel.invokeMethod('requestAccessibilityPermission');
    } catch (e) {
      debugPrint('Error requesting accessibility permission: $e');
    }
  }

  static Future<bool> isAccessibilityServiceEnabled() async {
    try {
      final result = await channel.invokeMethod<bool>('isAccessibilityServiceEnabled');
      return result ?? false;
    } catch (e) {
      debugPrint('Error checking accessibility service status: $e');
      return false;
    }
  }

  /// Android 10+ only lets an app capture the screen while a foreground
  /// service of type "mediaProjection" is running. Start it AFTER the user
  /// has accepted the capture prompt and BEFORE getDisplayMedia().
  static Future<void> startCaptureService() async {
    try {
      await channel.invokeMethod('startCaptureService');
    } catch (e) {
      debugPrint('Error starting capture service: $e');
    }
  }

  static Future<void> stopCaptureService() async {
    try {
      await channel.invokeMethod('stopCaptureService');
    } catch (e) {
      debugPrint('Error stopping capture service: $e');
    }
  }
}
