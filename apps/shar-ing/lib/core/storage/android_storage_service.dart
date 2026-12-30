import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Android external storage permissions (MANAGE_EXTERNAL_STORAGE / legacy),
/// public media folder presets (e.g. DCIM/Camera), and MediaScanner indexing.
class AndroidStorageService {
  static const MethodChannel _channel =
      MethodChannel('dev.sharing.shar_ing/storage');

  /// Returns true on non-Android platforms or when Android has external storage write access.
  static Future<bool> hasExternalStorageAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted =
          await _channel.invokeMethod<bool>('hasExternalStorageAccess');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the Android system permission screen to grant external storage access.
  static Future<void> requestExternalStorageAccess() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestExternalStorageAccess');
    } catch (_) {
      // Ignore if channel unavailable in tests
    }
  }

  /// Returns common public Android media folders (DCIM/Camera, Pictures/SHAR-ING, etc.).
  static Future<Map<String, String>> getPublicStoragePaths() async {
    if (!Platform.isAndroid) return {};
    try {
      final raw = await _channel
          .invokeMapMethod<String, String>('getPublicStoragePaths');
      return raw ?? {};
    } catch (_) {
      return {};
    }
  }

  /// Notifies Android MediaScanner so received photos/videos show up in Gallery immediately.
  static Future<void> scanMediaFiles(List<String> paths) async {
    if (!Platform.isAndroid || paths.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('scanMediaFiles', {'paths': paths});
    } catch (_) {
      // Best-effort media scan
    }
  }
}
