import 'dart:io';

import 'package:flutter/services.dart';

class ScreenCaptureGrant {
  const ScreenCaptureGrant({
    required this.granted,
    required this.width,
    required this.height,
  });

  final bool granted;
  final int width;
  final int height;
}

/// Bridges Android MediaProjection capture and RemoteControlAccessibilityService.
class AndroidMirrorService {
  static const MethodChannel _method =
      MethodChannel('dev.sharing.shar_ing/mirror');
  static const EventChannel _frames =
      EventChannel('dev.sharing.shar_ing/mirror_frames');
  static const EventChannel _audio =
      EventChannel('dev.sharing.shar_ing/mirror_audio');

  static Stream<Uint8List> get frameStream {
    if (!Platform.isAndroid) return const Stream.empty();
    return _frames
        .receiveBroadcastStream()
        .where((event) => event is Uint8List)
        .cast<Uint8List>();
  }

  static Stream<Uint8List> get audioStream {
    if (!Platform.isAndroid) return const Stream.empty();
    return _audio
        .receiveBroadcastStream()
        .where((event) => event is Uint8List)
        .cast<Uint8List>();
  }

  static Future<ScreenCaptureGrant> requestScreenCapture({
    int maxWidth = 540,
    int fps = 15,
    int quality = 65,
  }) async {
    if (!Platform.isAndroid) {
      return const ScreenCaptureGrant(granted: false, width: 0, height: 0);
    }
    try {
      final res = await _method.invokeMapMethod<String, dynamic>(
        'requestScreenCapture',
        {
          'maxWidth': maxWidth,
          'fps': fps,
          'quality': quality,
        },
      );
      return ScreenCaptureGrant(
        granted: res?['granted'] as bool? ?? false,
        width: (res?['width'] as num?)?.toInt() ?? 0,
        height: (res?['height'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const ScreenCaptureGrant(granted: false, width: 0, height: 0);
    }
  }

  static Future<void> stopScreenCapture() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod<void>('stopScreenCapture');
    } catch (_) {}
  }

  static Future<bool> isAccessibilityEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _method.invokeMethod<bool>('isAccessibilityEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod<void>('openAccessibilitySettings');
    } catch (_) {}
  }

  static Future<bool> performRemoteAction(Map<String, dynamic> action) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _method.invokeMethod<bool>('performRemoteAction', action) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
