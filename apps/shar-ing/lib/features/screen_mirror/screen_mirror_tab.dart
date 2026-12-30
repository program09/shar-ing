import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/bridge/generated/api.dart' as rust_api;
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';

class ScreenMirrorTab extends StatefulWidget {
  const ScreenMirrorTab({super.key, required this.controller});

  final SharingController controller;

  @override
  State<ScreenMirrorTab> createState() => _ScreenMirrorTabState();
}

class _ScreenMirrorTabState extends State<ScreenMirrorTab> {
  String? _selectedDeviceId;
  Offset? _dragStartNorm;
  DateTime? _dragStartTime;

  Future<void> _toggleAudio(BuildContext context) async {
    final controller = widget.controller;
    if (controller.mirrorAudioEnabled) {
      await controller.setMirrorAudioEnabled(false);
      return;
    }
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.volume_up_rounded),
        title: Text(s.audioConfirmTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Text(s.audioConfirmBody(controller.activeMirrorDeviceName)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.volume_up_rounded, size: 18),
            label: Text(s.enableAudioButton),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await controller.setMirrorAudioEnabled(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final pairedAndroids = widget.controller.discoveredDevices
        .where(
          (d) =>
              widget.controller.isDevicePaired(d.deviceId) &&
              d.platform == 'android',
        )
        .toList();

    rust_api.DiscoveredDeviceDto? target;
    if (pairedAndroids.isNotEmpty) {
      target = pairedAndroids.firstWhere(
        (d) => d.deviceId == _selectedDeviceId,
        orElse: () => pairedAndroids.first,
      );
    }

    final isActive = widget.controller.isMirrorActive;
    final isConnecting = widget.controller.isMirrorConnecting;
    final aspectRatio = widget.controller.mirrorAspectRatio;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: pairedAndroids.isEmpty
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
                          TextButton.icon(
                            onPressed: widget.controller.rescanNetwork,
                            icon: const Icon(Icons.refresh, size: 17),
                            label: Text(s.refresh),
                          ),
                        ],
                      )
                    : DropdownButtonFormField<String>(
                        initialValue: target?.deviceId,
                        decoration: InputDecoration(
                          labelText: s.destinationDevice,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: pairedAndroids
                            .map(
                              (d) => DropdownMenuItem(
                                value: d.deviceId,
                                child: Text(d.deviceName),
                              ),
                            )
                            .toList(),
                        onChanged: isActive
                            ? null
                            : (val) => setState(() => _selectedDeviceId = val),
                      ),
              ),
              const SizedBox(width: 12),
              if (isActive && !widget.controller.isMirrorDetached) ...[
                OutlinedButton.icon(
                  onPressed: widget.controller.detachMirrorWindow,
                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                  label: Text(s.popOutWindow),
                ),
                const SizedBox(width: 8),
              ],
              if (isActive || isConnecting)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        theme.colorScheme.errorContainer,
                    foregroundColor:
                        theme.colorScheme.onErrorContainer,
                  ),
                  onPressed: widget.controller.stopMirrorSession,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(s.disconnectScreen),
                )
              else
                FilledButton.icon(
                  onPressed: target != null
                      ? () => widget.controller.startMirrorSession(target!)
                      : null,
                  icon: const Icon(Icons.screen_share_outlined, size: 18),
                  label: Text(s.connectScreen),
                ),
            ],
          ),
        ),
        Expanded(
          child: widget.controller.isMirrorDetached
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.picture_in_picture_alt_rounded,
                            size: 52,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.floatingWindowActiveTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.floatingWindowActiveBody,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _toggleAudio(context),
                                icon: Icon(
                                  widget.controller.mirrorAudioEnabled
                                      ? Icons.volume_up_rounded
                                      : Icons.volume_off_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  widget.controller.mirrorAudioEnabled
                                      ? s.muteAudioAction
                                      : s.enableAudioAction,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    widget.controller.setMirrorScreenDim(
                                  !widget.controller.mirrorScreenDimmed,
                                ),
                                icon: Icon(
                                  widget.controller.mirrorScreenDimmed
                                      ? Icons.brightness_high_rounded
                                      : Icons.brightness_low_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  widget.controller.mirrorScreenDimmed
                                      ? s.restorePhoneScreenAction
                                      : s.dimPhoneScreenAction,
                                ),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: widget.controller.attachMirrorWindow,
                                icon: const Icon(
                                  Icons.call_received_rounded,
                                  size: 18,
                                ),
                                label: Text(s.dockBackWindow),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : (!isActive && !isConnecting)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.phonelink_rounded,
                            size: 54,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.screenMirrorEmptyTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.screenMirrorEmptyBody,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: AspectRatio(
                            aspectRatio: aspectRatio,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.18)
                                      : Colors.black.withValues(alpha: 0.2),
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.28),
                                    blurRadius: 24,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final w = constraints.maxWidth.clamp(1.0, 9999.0);
                                  final h = constraints.maxHeight.clamp(1.0, 9999.0);
                                  return Listener(
                                    behavior: HitTestBehavior.opaque,
                                    onPointerSignal: (event) {
                                      if (event is PointerScrollEvent && isActive) {
                                        final dy = event.scrollDelta.dy;
                                        if (dy.abs() > 2) {
                                          final startY = dy > 0 ? 0.68 : 0.32;
                                          final endY = dy > 0 ? 0.32 : 0.68;
                                          widget.controller.sendRemoteSwipe(
                                            0.5,
                                            startY,
                                            0.5,
                                            endY,
                                            220,
                                          );
                                        }
                                      }
                                    },
                                    onPointerDown: (event) {
                                      if (!isActive) return;
                                      _dragStartNorm = Offset(
                                        (event.localPosition.dx / w)
                                            .clamp(0.0, 1.0),
                                        (event.localPosition.dy / h)
                                            .clamp(0.0, 1.0),
                                      );
                                      _dragStartTime = DateTime.now();
                                    },
                                    onPointerUp: (event) {
                                      if (!isActive || _dragStartNorm == null) {
                                        return;
                                      }
                                      final endNorm = Offset(
                                        (event.localPosition.dx / w)
                                            .clamp(0.0, 1.0),
                                        (event.localPosition.dy / h)
                                            .clamp(0.0, 1.0),
                                      );
                                      final dist =
                                          (endNorm - _dragStartNorm!).distance;
                                      final elapsed = _dragStartTime != null
                                          ? DateTime.now()
                                              .difference(_dragStartTime!)
                                              .inMilliseconds
                                          : 180;
                                      if (dist < 0.025) {
                                        widget.controller.sendRemoteTap(
                                          endNorm.dx,
                                          endNorm.dy,
                                        );
                                      } else {
                                        widget.controller.sendRemoteSwipe(
                                          _dragStartNorm!.dx,
                                          _dragStartNorm!.dy,
                                          endNorm.dx,
                                          endNorm.dy,
                                          elapsed.clamp(100, 700),
                                        );
                                      }
                                      _dragStartNorm = null;
                                      _dragStartTime = null;
                                    },
                                    onPointerCancel: (_) {
                                      _dragStartNorm = null;
                                      _dragStartTime = null;
                                    },
                                    child: _PhoneViewport(
                                      controller: widget.controller,
                                      connectingLabel: s.connectingScreen,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Side remote-control action dock
                    Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 12,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _RemoteActionButton(
                                icon: Icons.arrow_back_rounded,
                                label: s.backAction,
                                enabled: isActive,
                                onPressed: () => widget.controller
                                    .sendRemoteGlobalAction('back'),
                              ),
                              const SizedBox(height: 8),
                              _RemoteActionButton(
                                icon: Icons.circle_outlined,
                                label: s.homeAction,
                                enabled: isActive,
                                onPressed: () => widget.controller
                                    .sendRemoteGlobalAction('home'),
                              ),
                              const SizedBox(height: 8),
                              _RemoteActionButton(
                                icon: Icons.crop_square_rounded,
                                label: s.recentsAction,
                                enabled: isActive,
                                onPressed: () => widget.controller
                                    .sendRemoteGlobalAction('recents'),
                              ),
                              const Divider(height: 20),
                              _RemoteActionButton(
                                icon: Icons.notifications_none_rounded,
                                label: s.notificationsAction,
                                enabled: isActive,
                                onPressed: () => widget.controller
                                    .sendRemoteGlobalAction('notifications'),
                              ),
                              const SizedBox(height: 8),
                              _RemoteActionButton(
                                icon: Icons.lock_outline_rounded,
                                label: s.lockAction,
                                enabled: isActive,
                                onPressed: () => widget.controller
                                    .sendRemoteGlobalAction('lock'),
                              ),
                              const Divider(height: 20),
                              _RemoteActionButton(
                                icon: widget.controller.mirrorAudioEnabled
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                label: widget.controller.mirrorAudioEnabled
                                    ? s.muteAudioAction
                                    : s.enableAudioAction,
                                enabled: isActive,
                                active: widget.controller.mirrorAudioEnabled,
                                onPressed: () => _toggleAudio(context),
                              ),
                              const SizedBox(height: 8),
                              _RemoteActionButton(
                                icon: widget.controller.mirrorScreenDimmed
                                    ? Icons.brightness_high_rounded
                                    : Icons.brightness_low_rounded,
                                label: widget.controller.mirrorScreenDimmed
                                    ? s.restorePhoneScreenAction
                                    : s.dimPhoneScreenAction,
                                enabled: isActive,
                                active: widget.controller.mirrorScreenDimmed,
                                onPressed: () =>
                                    widget.controller.setMirrorScreenDim(
                                  !widget.controller.mirrorScreenDimmed,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _PhoneViewport extends StatelessWidget {
  const _PhoneViewport({
    required this.controller,
    required this.connectingLabel,
  });

  final SharingController controller;
  final String connectingLabel;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: controller.mirrorFrameNotifier,
      builder: (context, frame, _) {
        if (frame == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Colors.white),
                  const SizedBox(height: 14),
                  Text(
                    connectingLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          );
        }
        return Image.memory(
          frame,
          fit: BoxFit.fill,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
        );
      },
    );
  }
}

class _RemoteActionButton extends StatelessWidget {
  const _RemoteActionButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: label,
      child: IconButton(
        onPressed: enabled ? onPressed : null,
        style: active
            ? IconButton.styleFrom(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
              )
            : null,
        icon: Icon(icon, size: 20),
      ),
    );
  }
}
