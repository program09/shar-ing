import 'dart:io';

import 'package:flutter/services.dart';

/// Opens or reveals received photo/video files natively on macOS and Android.
class FileOpenerService {
  static const MethodChannel _channel =
      MethodChannel('dev.sharing.shar_ing/files');

  static Future<bool> fileExists(String path) async {
    if (path.isEmpty) return false;
    return File(path).exists();
  }

  /// Syncs macOS NSWindow.appearance (aqua / darkAqua / system) so the native
  /// translucent sidebar matches the user's chosen in-app theme mode.
  static Future<void> setMacOsWindowAppearance(String mode) async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>(
        'setWindowAppearance',
        {'mode': mode},
      );
    } catch (_) {
      // Ignore in tests or if channel unavailable
    }
  }

  /// Opens the file in the OS default viewer (Preview/QuickTime on macOS, Gallery/Video player on Android).
  static Future<bool> openFile(String path) async {
    if (!await fileExists(path)) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Reveals the file in Finder on macOS (or opens it on Android).
  static Future<bool> revealInFolder(String path) async {
    if (!await fileExists(path)) return false;
    try {
      final ok =
          await _channel.invokeMethod<bool>('revealInFolder', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static final Map<String, Uint8List?> _videoThumbCache = {};

  /// Opens the native OS Share Sheet (WhatsApp, AirDrop, Mail, Telegram, etc.) for this file.
  static Future<bool> shareFile(String path) async {
    if (!await fileExists(path)) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Extracts and caches a JPEG thumbnail frame for a local video without altering the original file.
  static Future<Uint8List?> getVideoThumbnail(String path) async {
    if (_videoThumbCache.containsKey(path)) {
      return _videoThumbCache[path];
    }
    if (!await fileExists(path)) return null;
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'getVideoThumbnail',
        {'path': path},
      );
      if (_videoThumbCache.length >= 100) {
        _videoThumbCache.remove(_videoThumbCache.keys.first);
      }
      _videoThumbCache[path] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }
}
