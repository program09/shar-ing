import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';
import '../../shared/file_preview_widget.dart';
import '../media_gallery/media_picker_service.dart';

class TransfersTab extends StatefulWidget {
  const TransfersTab({super.key, required this.controller});

  final SharingController controller;

  @override
  State<TransfersTab> createState() => _TransfersTabState();
}

class _TransfersTabState extends State<TransfersTab> {
  String _filter = 'all'; // 'all', 'send', 'receive'

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final active = widget.controller.activeTransfers;
    final allHistory = widget.controller.history;
    final history = _filter == 'all'
        ? allHistory
        : allHistory.where((e) => e.direction == _filter).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          s.activeTransfers,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (active.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                s.noActiveTransfers,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          ...active.map((t) {
            final isReceive = t.direction == 'receive';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isReceive ? Icons.download : Icons.upload,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t.fileName.isNotEmpty
                                  ? t.fileName
                                  : (isReceive ? s.receiving : s.sending),
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                widget.controller.cancelTransfer(t.transferId),
                            icon: const Icon(Icons.cancel_outlined, size: 18),
                            label: Text(s.cancel),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: t.progress),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${formatBytes(t.bytesTransferred)} / ${formatBytes(t.totalBytes)}',
                            style: theme.textTheme.bodySmall,
                          ),
                          Text(
                            '${(t.progress * 100).toStringAsFixed(0)}% · ${formatSpeed(t.speedBytesPerSec)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        const SizedBox(height: 24),
        Row(
          children: [
            Text(
              s.history,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (allHistory.isNotEmpty)
              TextButton.icon(
                onPressed: widget.controller.clearHistory,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(s.clear),
              ),
          ],
        ),
        if (allHistory.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(s.allCount(allHistory.length)),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
              ChoiceChip(
                label: Text(s.sentFilter),
                selected: _filter == 'send',
                onSelected: (_) => setState(() => _filter = 'send'),
              ),
              ChoiceChip(
                label: Text(s.receivedFilter),
                selected: _filter == 'receive',
                onSelected: (_) => setState(() => _filter = 'receive'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (history.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                allHistory.isEmpty ? s.noHistoryYet : s.noHistoryForFilter,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          ...history.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _HistoryTransferCard(
                controller: widget.controller,
                entry: entry,
              ),
            ),
          ),
      ],
    );
  }
}

class _HistoryTransferCard extends StatelessWidget {
  const _HistoryTransferCard({
    required this.controller,
    required this.entry,
  });

  final SharingController controller;
  final TransferHistoryEntry entry;

  int get _pathCount {
    final relLen = entry.relativePaths.length;
    final savedLen = entry.savedPaths.length;
    return relLen > savedLen ? relLen : savedLen;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final isReceive = entry.direction == 'receive';
    final dt = DateTime.fromMillisecondsSinceEpoch(entry.timestampMs);
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: entry.succeeded
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.errorContainer,
                  child: Icon(
                    entry.succeeded
                        ? (isReceive ? Icons.download_done : Icons.upload_file)
                        : Icons.error_outline,
                    size: 18,
                    color: entry.succeeded
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onErrorContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.succeeded
                            ? (isReceive
                                ? s.receivedFrom(entry.peerDeviceName)
                                : s.sentTo(entry.peerDeviceName))
                            : s.transferFailedOrCancelled,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        entry.succeeded
                            ? s.filesCountSummary(
                                entry.fileCount,
                                formatBytes(entry.totalBytes),
                                dateStr,
                              )
                            : '${entry.errorMessage ?? 'Error'} · $dateStr',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (entry.verified)
                  Tooltip(
                    message: s.integrityVerified,
                    child: Icon(
                      Icons.verified_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                if (entry.id != null)
                  IconButton(
                    tooltip: s.removeFromHistory,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => controller.deleteHistoryEntry(entry.id!),
                  ),
              ],
            ),
            if (entry.baseDir != null && entry.baseDir!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                s.folderLabel(entry.baseDir!),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (entry.succeeded && _pathCount > 0) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: List.generate(_pathCount, (index) {
                  final absPath =
                      controller.resolveHistoryFilePath(entry, index);
                  final relPath = controller.displayRelativePath(entry, index);
                  return _HistoryFileTile(
                    controller: controller,
                    entry: entry,
                    fileIndex: index,
                    absPath: absPath,
                    relPath: relPath,
                  );
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HistoryFileTile extends StatelessWidget {
  const _HistoryFileTile({
    required this.controller,
    required this.entry,
    required this.fileIndex,
    required this.absPath,
    required this.relPath,
  });

  final SharingController controller;
  final TransferHistoryEntry entry;
  final int fileIndex;
  final String absPath;
  final String relPath;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final exists = absPath.isNotEmpty && File(absPath).existsSync();
    final kind = MediaPickerService.classifyFile(relPath);

    return SizedBox(
      width: 175,
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: exists
                  ? () => controller.openHistoryFile(absPath)
                  : () => controller.relocateHistoryFile(entry, fileIndex),
              child: SizedBox(
                height: 118,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (exists)
                      FilePreviewWidget(
                        path: absPath,
                        fileName: relPath,
                        kind: kind,
                        cacheWidth: 260,
                      )
                    else
                      Container(
                        color: theme.colorScheme.errorContainer
                            .withValues(alpha: 0.45),
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.folder_off_outlined,
                              size: 28,
                              color: theme.colorScheme.error,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.movedOrDeleted,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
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
                          fileBadgeLabel(context, relPath, kind),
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Text(
                relPath,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: exists
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: s.open,
                          icon: const Icon(Icons.open_in_new, size: 18),
                          onPressed: () => controller.openHistoryFile(absPath),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: s.shareTooltip,
                          icon: const Icon(Icons.share_outlined, size: 18),
                          onPressed: () => controller.shareHistoryFile(absPath),
                        ),
                        if (Platform.isMacOS)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: s.showInFinder,
                            icon: const Icon(Icons.folder_open, size: 18),
                            onPressed: () =>
                                controller.revealHistoryFile(absPath),
                          ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () =>
                            controller.relocateHistoryFile(entry, fileIndex),
                        icon: const Icon(Icons.find_replace, size: 16),
                        label: Text(s.locateFile),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
