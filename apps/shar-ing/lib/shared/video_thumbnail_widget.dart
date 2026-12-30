import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/storage/file_opener_service.dart';

/// Displays a real hardware-decoded video frame thumbnail with a subtle play overlay,
/// falling back cleanly to a video icon while loading or if unavailable.
class VideoThumbnailWidget extends StatefulWidget {
  const VideoThumbnailWidget({super.key, required this.path});

  final String path;

  @override
  State<VideoThumbnailWidget> createState() => _VideoThumbnailWidgetState();
}

class _VideoThumbnailWidgetState extends State<VideoThumbnailWidget> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _future = FileOpenerService.getVideoThumbnail(widget.path);
  }

  @override
  void didUpdateWidget(covariant VideoThumbnailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _future = FileOpenerService.getVideoThumbnail(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
              Container(
                color: Colors.black26,
                child: const Center(
                  child: Icon(
                    Icons.play_circle_fill,
                    size: 38,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          );
        }

        return Container(
          color: theme.colorScheme.secondaryContainer,
          child: Center(
            child: Icon(
              Icons.play_circle_outline,
              size: 40,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
        );
      },
    );
  }
}
