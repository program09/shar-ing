import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/bridge/generated/api.dart' as rust_api;
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';
import '../../shared/file_preview_widget.dart';
import 'media_picker_service.dart';

enum _PickAction { anyFile, photosAndVideos, documents, audio }

class MediaGalleryTab extends StatefulWidget {
  const MediaGalleryTab({
    super.key,
    required this.controller,
    this.initialTargetDeviceId,
  });

  final SharingController controller;
  final String? initialTargetDeviceId;

  @override
  State<MediaGalleryTab> createState() => _MediaGalleryTabState();
}

class _MediaGalleryTabState extends State<MediaGalleryTab> {
  String? _selectedTargetId;
  bool _dropZoneHovered = false;

  @override
  void initState() {
    super.initState();
    _selectedTargetId = widget.initialTargetDeviceId;
  }

  @override
  void didUpdateWidget(covariant MediaGalleryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTargetDeviceId != null &&
        widget.initialTargetDeviceId != oldWidget.initialTargetDeviceId) {
      _selectedTargetId = widget.initialTargetDeviceId;
    }
  }

  List<PopupMenuEntry<_PickAction>> _buildPickMenuItems(AppStrings s) => [
    PopupMenuItem(
      value: _PickAction.anyFile,
      child: Row(
        children: [
          const Icon(Icons.upload_file_outlined, size: 18),
          const SizedBox(width: 10),
          Text(s.anyFile),
        ],
      ),
    ),
    PopupMenuItem(
      value: _PickAction.photosAndVideos,
      child: Row(
        children: [
          const Icon(Icons.perm_media_outlined, size: 18),
          const SizedBox(width: 10),
          Text(s.photosAndVideos),
        ],
      ),
    ),
    PopupMenuItem(
      value: _PickAction.documents,
      child: Row(
        children: [
          const Icon(Icons.description_outlined, size: 18),
          const SizedBox(width: 10),
          Text(s.documents),
        ],
      ),
    ),
    PopupMenuItem(
      value: _PickAction.audio,
      child: Row(
        children: [
          const Icon(Icons.audiotrack_outlined, size: 18),
          const SizedBox(width: 10),
          Text(s.audio),
        ],
      ),
    ),
  ];

  void _handlePickAction(_PickAction action) {
    switch (action) {
      case _PickAction.anyFile:
        widget.controller.pickAnyFiles();
      case _PickAction.photosAndVideos:
        widget.controller.pickMedia();
      case _PickAction.documents:
        widget.controller.pickDocuments();
      case _PickAction.audio:
        widget.controller.pickAudio();
    }
  }

  Future<void> _showFloatingPickerMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final s = AppStrings.of(context);
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final chosen = await showMenu<_PickAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      items: _buildPickMenuItems(s),
    );
    if (chosen != null) {
      _handlePickAction(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final selected = widget.controller.selectedMedia;
    final pairedOnline = widget.controller.discoveredDevices
        .where((d) => widget.controller.isDevicePaired(d.deviceId))
        .toList();

    rust_api.DiscoveredDeviceDto? activeTarget;
    if (pairedOnline.isNotEmpty) {
      activeTarget = pairedOnline.firstWhere(
        (d) => d.deviceId == _selectedTargetId,
        orElse: () => pairedOnline.first,
      );
    }

    return Column(
      children: [
        if (selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.selectedSummary(
                      selected.length,
                      formatBytes(widget.controller.selectedTotalBytes),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                PopupMenuButton<_PickAction>(
                  tooltip: s.anyFile,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onSelected: _handlePickAction,
                  itemBuilder: (_) => _buildPickMenuItems(s),
                  child: IgnorePointer(
                    child: FilledButton.tonalIcon(
                      onPressed: () {},
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(s.anyFile),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: widget.controller.clearSelectedMedia,
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: Text(s.clear),
                ),
              ],
            ),
          ),
        Expanded(
          child: selected.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _dropZoneHovered = true),
                      onExit: (_) => setState(() => _dropZoneHovered = false),
                      child: GestureDetector(
                        onTapUp: (details) => _showFloatingPickerMenu(
                          context,
                          details.globalPosition,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          constraints: const BoxConstraints(
                            maxWidth: 440,
                            minHeight: 220,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 36,
                          ),
                          decoration: BoxDecoration(
                            color: _dropZoneHovered
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.08)
                                : theme.colorScheme.surfaceContainerLow
                                    .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: _dropZoneHovered
                                  ? theme.colorScheme.primary
                                      .withValues(alpha: 0.55)
                                  : theme.colorScheme.outlineVariant,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_circle_outline_rounded,
                                size: 48,
                                color: _dropZoneHovered
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                Platform.isMacOS
                                    ? s.dropOrSelectMac
                                    : s.selectOriginalsMobile,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                s.supportedFormatsHint,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.85,
                  ),
                  itemCount: selected.length,
                  itemBuilder: (context, index) {
                    final item = selected[index];
                    final sendProgress =
                        widget.controller.sendProgressForPath(item.path);
                    return _MediaTile(
                      item: item,
                      sendProgress: sendProgress,
                      onRemove: sendProgress == null
                          ? () =>
                              widget.controller.removeSelectedMedia(item.path)
                          : null,
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: pairedOnline.isEmpty
                    ? Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.controller.pairedDevices.isNotEmpty
                                  ? s.pairedOfflineHint
                                  : s.pairFirstHint,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (widget.controller.pairedDevices.isNotEmpty)
                            TextButton.icon(
                              onPressed: widget.controller.rescanNetwork,
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(s.refresh),
                            ),
                        ],
                      )
                    : DropdownButtonFormField<String>(
                        initialValue: activeTarget?.deviceId,
                        decoration: InputDecoration(
                          labelText: s.destinationDevice,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: pairedOnline
                            .map(
                              (d) => DropdownMenuItem(
                                value: d.deviceId,
                                child: Text(d.deviceName),
                              ),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedTargetId = val),
                      ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: (activeTarget != null &&
                        selected.isNotEmpty &&
                        !widget.controller.hasActiveSend)
                    ? () => widget.controller.sendSelectedMediaTo(activeTarget!)
                    : null,
                icon: Icon(
                  widget.controller.hasActiveSend
                      ? Icons.hourglass_top
                      : Icons.send,
                ),
                label: Text(
                  widget.controller.hasActiveSend ? s.sending : s.send,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.item,
    required this.onRemove,
    this.sendProgress,
  });

  final SelectedMediaItem item;
  final VoidCallback? onRemove;
  final ItemSendProgress? sendProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final sending = sendProgress;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                FilePreviewWidget(
                  path: item.path,
                  fileName: item.fileName,
                  kind: item.kind,
                  cacheWidth: 320,
                ),
                if (sending != null)
                  Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (sending.queued) ...[
                          const Icon(
                            Icons.schedule,
                            color: Colors.white,
                            size: 24,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.queued,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else if (sending.verifying) ...[
                          const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.verifyingFile,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else ...[
                          Text(
                            '${(sending.progress * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: sending.progress,
                            backgroundColor: Colors.white24,
                            color: Colors.lightBlueAccent,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            formatSpeed(sending.speedBytesPerSec),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (onRemove != null)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      onPressed: onRemove,
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ),
                Positioned(
                  bottom: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      fileBadgeLabel(context, item.fileName, item.kind),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
                Text(
                  sending != null && !sending.queued
                      ? '${formatBytes(sending.bytesTransferred)} / ${formatBytes(sending.totalBytes)}'
                      : formatBytes(item.sizeBytes),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
