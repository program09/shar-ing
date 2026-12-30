import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

/// File category for UI presentation; SHAR-ING transfers any file in original bytes.
enum MediaItemKind { photo, video, audio, document, archive, other }

/// Represents a user-selected file ready for lossless transfer.
class SelectedMediaItem {
  const SelectedMediaItem({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    required this.kind,
    this.mimeType,
  });

  final String path;
  final String fileName;
  final int sizeBytes;
  final MediaItemKind kind;
  final String? mimeType;

  bool get isPhoto => kind == MediaItemKind.photo;
  bool get isVideo => kind == MediaItemKind.video;
  bool get isAudio => kind == MediaItemKind.audio;
  bool get isDocument => kind == MediaItemKind.document;
  bool get isArchive => kind == MediaItemKind.archive;
}

/// Result of a file picking operation, including any skipped/unavailable warnings.
class MediaPickResult {
  const MediaPickResult({
    required this.items,
    this.warnings = const [],
  });

  final List<SelectedMediaItem> items;
  final List<String> warnings;
}

/// Native file & media picker service for Android & macOS.
/// Supports photos, videos, documents, audio, archives, and any other file type
/// while preserving original bytes (no compression or conversion).
class MediaPickerService {
  MediaPickerService({ImagePicker? imagePicker})
      : _imagePicker = imagePicker ?? ImagePicker();

  final ImagePicker _imagePicker;

  static const Set<String> photoExtensions = {
    'jpg',
    'jpeg',
    'png',
    'heic',
    'heif',
    'webp',
    'gif',
    'bmp',
    'tif',
    'tiff',
    'svg',
    'dng',
    'raw',
  };

  static const Set<String> videoExtensions = {
    'mp4',
    'mov',
    'm4v',
    'mkv',
    'avi',
    'webm',
    '3gp',
  };

  static const Set<String> audioExtensions = {
    'mp3',
    'm4a',
    'wav',
    'flac',
    'aac',
    'ogg',
    'opus',
    'wma',
  };

  static const Set<String> documentExtensions = {
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'txt',
    'md',
    'csv',
    'rtf',
    'odt',
    'ods',
    'odp',
    'pages',
    'numbers',
    'key',
    'epub',
    'json',
    'xml',
  };

  static const Set<String> archiveExtensions = {
    'zip',
    'rar',
    '7z',
    'tar',
    'gz',
    'bz2',
    'xz',
    'dmg',
    'apk',
  };

  static const List<String> allMediaExtensions = [
    'jpg',
    'jpeg',
    'png',
    'heic',
    'heif',
    'webp',
    'gif',
    'mp4',
    'mov',
    'm4v',
    'mkv',
    'webm',
  ];

  /// Classifies any file by extension/MIME for visual presentation.
  static MediaItemKind classifyFile(String fileName, {String? mimeType}) {
    final ext = p.extension(fileName).replaceFirst('.', '').toLowerCase();
    if (photoExtensions.contains(ext)) return MediaItemKind.photo;
    if (videoExtensions.contains(ext)) return MediaItemKind.video;
    if (audioExtensions.contains(ext)) return MediaItemKind.audio;
    if (documentExtensions.contains(ext)) return MediaItemKind.document;
    if (archiveExtensions.contains(ext)) return MediaItemKind.archive;

    if (mimeType != null) {
      final lower = mimeType.toLowerCase();
      if (lower.startsWith('image/')) return MediaItemKind.photo;
      if (lower.startsWith('video/')) return MediaItemKind.video;
      if (lower.startsWith('audio/')) return MediaItemKind.audio;
      if (lower.startsWith('text/') || lower == 'application/pdf') {
        return MediaItemKind.document;
      }
      if (lower.contains('zip') ||
          lower.contains('compressed') ||
          lower.contains('tar')) {
        return MediaItemKind.archive;
      }
    }
    return MediaItemKind.other;
  }

  /// Opens the native OS file picker for ANY file type (multi-select) on macOS & Android.
  Future<MediaPickResult> pickAnyFiles() async {
    final files = await openFiles();
    return _validateFiles(files);
  }

  /// Opens the native file picker filtered for documents.
  Future<MediaPickResult> pickDocuments() async {
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Documents',
          extensions: documentExtensions.toList(),
        ),
      ],
    );
    return _validateFiles(files);
  }

  /// Opens the native file picker filtered for audio files.
  Future<MediaPickResult> pickAudio() async {
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Audio',
          extensions: audioExtensions.toList(),
        ),
      ],
    );
    return _validateFiles(files);
  }

  /// Opens the platform-appropriate picker for multiple photos and/or videos.
  Future<MediaPickResult> pickMedia({
    bool photosOnly = false,
    bool videosOnly = false,
  }) async {
    if (Platform.isMacOS) {
      return _pickOnMacOS(photosOnly: photosOnly, videosOnly: videosOnly);
    }
    return _pickOnAndroid(photosOnly: photosOnly, videosOnly: videosOnly);
  }

  /// Lets the user choose a destination folder (or returns null if cancelled).
  Future<String?> pickDestinationDirectory({String? initialDirectory}) async {
    return getDirectoryPath(
      initialDirectory: initialDirectory,
      confirmButtonText: 'Usar esta carpeta',
    );
  }

  /// Validates raw local file paths (e.g., from macOS drag-and-drop) for any file type
  /// without modifying original bytes.
  Future<MediaPickResult> validatePaths(List<String> paths) async {
    final xfiles = paths.map((path) => XFile(path)).toList();
    return _validateFiles(xfiles);
  }

  Future<MediaPickResult> _pickOnMacOS({
    required bool photosOnly,
    required bool videosOnly,
  }) async {
    final List<XTypeGroup> groups;
    if (photosOnly) {
      groups = [
        XTypeGroup(
          label: 'Photos',
          extensions: photoExtensions.toList(),
        ),
      ];
    } else if (videosOnly) {
      groups = [
        XTypeGroup(
          label: 'Videos',
          extensions: videoExtensions.toList(),
        ),
      ];
    } else {
      groups = [
        const XTypeGroup(
          label: 'Photos & videos',
          extensions: allMediaExtensions,
        ),
      ];
    }

    final files = await openFiles(acceptedTypeGroups: groups);
    return _validateFiles(files);
  }

  Future<MediaPickResult> _pickOnAndroid({
    required bool photosOnly,
    required bool videosOnly,
  }) async {
    final List<XFile> picked;
    if (videosOnly) {
      final video = await _imagePicker.pickVideo(source: ImageSource.gallery);
      picked = video != null ? [video] : [];
    } else if (photosOnly) {
      picked = await _imagePicker.pickMultiImage();
    } else {
      picked = await _imagePicker.pickMultipleMedia();
    }
    return _validateFiles(picked);
  }

  Future<MediaPickResult> _validateFiles(List<XFile> files) async {
    final items = <SelectedMediaItem>[];
    final warnings = <String>[];

    for (final xfile in files) {
      final path = xfile.path;
      final fileName = xfile.name.isNotEmpty ? xfile.name : p.basename(path);
      final kind = classifyFile(fileName, mimeType: xfile.mimeType);

      final file = File(path);
      if (!await file.exists()) {
        warnings.add(
          '"$fileName" no está disponible localmente (posiblemente en la nube). Descárgalo primero.',
        );
        continue;
      }

      final stat = await file.stat();
      if (stat.size <= 0) {
        warnings.add('"$fileName" está vacío (0 bytes) y no se puede transferir.');
        continue;
      }

      items.add(
        SelectedMediaItem(
          path: path,
          fileName: fileName,
          sizeBytes: stat.size,
          kind: kind,
          mimeType: xfile.mimeType,
        ),
      );
    }

    return MediaPickResult(items: items, warnings: warnings);
  }
}
