import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/l10n/app_strings.dart';
import '../features/media_gallery/media_picker_service.dart';
import 'video_thumbnail_widget.dart';

/// Returns a short uppercase badge label (e.g. PHOTO, VIDEO, PDF, MP3, ZIP, FILE).
String fileBadgeLabel(BuildContext context, String fileName, MediaItemKind kind) {
  final s = AppStrings.of(context);
  if (kind == MediaItemKind.photo) return s.photoBadge;
  if (kind == MediaItemKind.video) return s.videoBadge;
  final ext = p.extension(fileName).replaceFirst('.', '').toUpperCase();
  if (ext.isNotEmpty && ext.length <= 5) return ext;
  return switch (kind) {
    MediaItemKind.audio => 'AUDIO',
    MediaItemKind.document => 'DOC',
    MediaItemKind.archive => 'ZIP',
    _ => 'FILE',
  };
}

/// Renders a visual preview thumbnail for any file type without modifying original bytes.
class FilePreviewWidget extends StatelessWidget {
  const FilePreviewWidget({
    super.key,
    required this.path,
    required this.fileName,
    required this.kind,
    this.cacheWidth = 300,
  });

  final String path;
  final String fileName;
  final MediaItemKind kind;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    if (kind == MediaItemKind.photo) {
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Icons.broken_image_outlined, size: 34),
        ),
      );
    }

    if (kind == MediaItemKind.video) {
      return VideoThumbnailWidget(path: path);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ext = p.extension(fileName).replaceFirst('.', '').toLowerCase();

    final (IconData icon, Color tint) = switch (kind) {
      MediaItemKind.audio => (
          Icons.audiotrack_rounded,
          const Color(0xFFAF52DE),
        ),
      MediaItemKind.document when ext == 'pdf' => (
          Icons.picture_as_pdf_outlined,
          const Color(0xFFFF3B30),
        ),
      MediaItemKind.document when ext == 'xls' || ext == 'xlsx' || ext == 'csv' => (
          Icons.table_chart_outlined,
          const Color(0xFF34C759),
        ),
      MediaItemKind.document when ext == 'ppt' || ext == 'pptx' || ext == 'key' => (
          Icons.slideshow_outlined,
          const Color(0xFFFF9500),
        ),
      MediaItemKind.document => (
          Icons.description_outlined,
          const Color(0xFF007AFF),
        ),
      MediaItemKind.archive => (
          Icons.folder_zip_outlined,
          const Color(0xFFFF9500),
        ),
      _ => (
          Icons.insert_drive_file_outlined,
          const Color(0xFF8E8E93),
        ),
    };

    return Container(
      color: tint.withValues(alpha: isDark ? 0.22 : 0.12),
      child: Center(
        child: Icon(icon, size: 40, color: tint),
      ),
    );
  }
}
