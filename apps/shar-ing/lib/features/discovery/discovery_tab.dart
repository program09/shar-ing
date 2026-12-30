import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/bridge/generated/api.dart' as rust_api;
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';

class DiscoveryTab extends StatelessWidget {
  const DiscoveryTab({
    super.key,
    required this.controller,
    required this.onSelectDeviceForSend,
  });

  final SharingController controller;
  final ValueChanged<rust_api.DiscoveredDeviceDto> onSelectDeviceForSend;

  Future<void> _confirmPair(
    BuildContext context,
    rust_api.DiscoveredDeviceDto device,
  ) async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.link, size: 32),
        title: Text(s.confirmPairTitle),
        content: Text(s.confirmPairBody(device.deviceName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.pair),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.pairWithDevice(device);
    }
  }

  Future<void> _confirmUnpair(
    BuildContext context,
    rust_api.DiscoveredDeviceDto device,
  ) async {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.link_off, size: 32, color: theme.colorScheme.error),
        title: Text(s.confirmUnpairTitle),
        content: Text(s.confirmUnpairBody(device.deviceName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.unpair),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.unpairDevice(device.deviceId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final status = controller.status;
    final devices = controller.discoveredDevices;

    return RefreshIndicator(
      onRefresh: controller.rescanNetwork,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Icon(
                          status?.platform == 'macos'
                              ? Icons.laptop_mac
                              : Icons.phone_android,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status?.deviceName ?? 'SHAR-ING',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              status != null
                                  ? s.visibleOnLocalNetwork
                                  : s.startingConnection,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Chip(
                        avatar: Icon(
                          Icons.check_circle,
                          size: 16,
                          color: status != null
                              ? const Color(0xFF34C759)
                              : Colors.amber,
                        ),
                        label: Text(status != null ? s.active : s.starting),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${s.securityCode}: ${shortFingerprint(status.certFingerprint)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                s.nearbyDevices,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: s.searchNearbyTooltip,
                onPressed: controller.rescanNetwork,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (devices.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      Icons.wifi_find,
                      size: 48,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s.searchingDevicesTitle,
                      style: theme.textTheme.titleSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.searchingDevicesBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            ...devices.map((device) {
              final paired = controller.isDevicePaired(device.deviceId);
              final platformLabel =
                  device.platform == 'macos' ? 'Mac' : 'Android';
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      child: Icon(
                        device.platform == 'macos'
                            ? Icons.laptop_mac
                            : Icons.phone_android,
                      ),
                    ),
                    title: Text(
                      device.deviceName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '$platformLabel · ${paired ? s.pairedSecure : s.notPaired}',
                    ),
                    trailing: paired
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: s.unpair,
                                onPressed: () =>
                                    _confirmUnpair(context, device),
                                icon: Icon(
                                  Icons.link_off,
                                  size: 20,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(width: 4),
                              FilledButton.tonalIcon(
                                onPressed: () => onSelectDeviceForSend(device),
                                icon: const Icon(Icons.send_outlined, size: 18),
                                label: Text(s.send),
                              ),
                            ],
                          )
                        : OutlinedButton.icon(
                            onPressed: () => _confirmPair(context, device),
                            icon: const Icon(Icons.link, size: 18),
                            label: Text(s.pair),
                          ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
