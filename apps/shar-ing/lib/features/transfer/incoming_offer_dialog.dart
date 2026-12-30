import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/l10n/app_strings.dart';

class IncomingOfferDialog extends StatelessWidget {
  const IncomingOfferDialog({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onReject,
  });

  final PendingOfferPrompt offer;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final photoCount =
        offer.items.where((i) => i.mediaKind == 'photo').length;
    final videoCount =
        offer.items.where((i) => i.mediaKind == 'video').length;

    return AlertDialog(
      icon: const Icon(Icons.download_for_offline_outlined, size: 36),
      title: Text(s.incomingTransferTitle),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.incomingTransferBody(
                offer.senderDeviceName,
                offer.items.length,
                formatBytes(offer.totalBytes),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (photoCount > 0)
                  Chip(
                    avatar: const Icon(Icons.photo_outlined, size: 18),
                    label: Text(s.photosCountChip(photoCount)),
                  ),
                if (videoCount > 0)
                  Chip(
                    avatar: const Icon(Icons.videocam_outlined, size: 18),
                    label: Text(s.videosCountChip(videoCount)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: offer.items.length,
                separatorBuilder: (_, _) => const Divider(height: 8),
                itemBuilder: (context, index) {
                  final item = offer.items[index];
                  return Row(
                    children: [
                      Icon(
                        switch (item.mediaKind) {
                          'photo' => Icons.image_outlined,
                          'video' => Icons.movie_outlined,
                          'audio' => Icons.audiotrack_outlined,
                          'document' => Icons.description_outlined,
                          'archive' => Icons.folder_zip_outlined,
                          _ => Icons.insert_drive_file_outlined,
                        },
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.fileName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatBytes(item.sizeBytes),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Text(
              s.incomingTransferNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: onReject,
          child: Text(s.reject),
        ),
        FilledButton.icon(
          onPressed: onAccept,
          icon: const Icon(Icons.download),
          label: Text(s.acceptAndReceive),
        ),
      ],
    );
  }
}
