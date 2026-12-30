import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/bridge/generated/api.dart' as rust_api;
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';
import 'adb_scrcpy_service.dart';

enum _MirrorMode { lan, adbUsb, adbWifi }

class ScreenMirrorTab extends StatefulWidget {
  const ScreenMirrorTab({super.key, required this.controller});

  final SharingController controller;

  @override
  State<ScreenMirrorTab> createState() => _ScreenMirrorTabState();
}

class _ScreenMirrorTabState extends State<ScreenMirrorTab> {
  _MirrorMode _mode = _MirrorMode.lan;
  String? _selectedDeviceId;
  Offset? _dragStartNorm;
  DateTime? _dragStartTime;

  final _wifiAddressController = TextEditingController();
  final _pairAddressController = TextEditingController();
  final _pairCodeController = TextEditingController();
  bool _showPairWifi = false;
  bool _prefilledWifiIp = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.isAdbMirrorActive) {
      final serial = widget.controller.activeAdbSerial ?? '';
      final isWifi =
          serial.contains(':') || serial.contains('_adb-tls-connect');
      _mode = isWifi ? _MirrorMode.adbWifi : _MirrorMode.adbUsb;
    }
  }

  @override
  void dispose() {
    _wifiAddressController.dispose();
    _pairAddressController.dispose();
    _pairCodeController.dispose();
    super.dispose();
  }

  void _selectMode(_MirrorMode next) {
    if (_mode == next) return;
    setState(() => _mode = next);
    if (next == _MirrorMode.adbUsb || next == _MirrorMode.adbWifi) {
      widget.controller.refreshAdbDevices();
      if (next == _MirrorMode.adbWifi && !_prefilledWifiIp) {
        _prefillWifiEndpoint();
      }
    }
  }

  Future<void> _prefillWifiEndpoint() async {
    _prefilledWifiIp = true;
    final mdnsEndpoint =
        await widget.controller.discoverAdbMdnsConnectEndpoint();
    if (!mounted) return;
    if (mdnsEndpoint != null &&
        mdnsEndpoint.isNotEmpty &&
        _wifiAddressController.text.trim().isEmpty) {
      _wifiAddressController.text = mdnsEndpoint;
      return;
    }
    final pairedAndroid = widget.controller.discoveredDevices.where(
      (d) =>
          widget.controller.isDevicePaired(d.deviceId) &&
          d.platform == 'android',
    );
    if (pairedAndroid.isNotEmpty &&
        _wifiAddressController.text.trim().isEmpty) {
      _wifiAddressController.text = '${pairedAndroid.first.ipAddress}:5555';
    }
  }

  Future<void> _openQrPairingDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _AdbQrPairingDialog(controller: widget.controller),
    );
    if (mounted) {
      await widget.controller.refreshAdbDevices();
    }
  }

  Future<bool> _confirmAudioDialog(BuildContext context, String peerName) async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.volume_up_rounded),
        title: Text(s.audioConfirmTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Text(s.audioConfirmBody(peerName)),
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
    return confirmed == true;
  }

  Future<void> _toggleLanAudio(BuildContext context) async {
    final controller = widget.controller;
    if (controller.mirrorAudioEnabled) {
      await controller.setMirrorAudioEnabled(false);
      return;
    }
    final confirmed = await _confirmAudioDialog(
      context,
      controller.activeMirrorDeviceName,
    );
    if (confirmed && mounted) {
      await controller.setMirrorAudioEnabled(true);
    }
  }

  Future<void> _toggleAdbAudio(BuildContext context, bool nextValue) async {
    final controller = widget.controller;
    if (!nextValue) {
      controller.setAdbAudioEnabled(false);
      return;
    }
    final confirmed = await _confirmAudioDialog(context, 'Android');
    if (confirmed && mounted) {
      controller.setAdbAudioEnabled(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final anyMirrorRunning = widget.controller.isMirrorActive ||
        widget.controller.isMirrorConnecting ||
        widget.controller.isAdbMirrorActive;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              SegmentedButton<_MirrorMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _MirrorMode.lan,
                    icon: const Icon(Icons.wifi_rounded, size: 16),
                    label: Text(s.mirrorModeLan),
                  ),
                  ButtonSegment(
                    value: _MirrorMode.adbUsb,
                    icon: const Icon(Icons.usb_rounded, size: 16),
                    label: Text(s.mirrorModeAdbUsb),
                  ),
                  ButtonSegment(
                    value: _MirrorMode.adbWifi,
                    icon: const Icon(Icons.wifi_tethering_rounded, size: 16),
                    label: Text(s.mirrorModeAdbWifi),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) => _selectMode(sel.first),
              ),
              const Spacer(),
              if (_mode != _MirrorMode.lan)
                IconButton(
                  tooltip: s.refresh,
                  onPressed: (widget.controller.adbLoading || anyMirrorRunning)
                      ? null
                      : widget.controller.refreshAdbDevices,
                  icon: widget.controller.adbLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 19),
                ),
            ],
          ),
        ),
        Expanded(
          child: switch (_mode) {
            _MirrorMode.lan => _buildLanMirrorView(context),
            _MirrorMode.adbUsb => _buildAdbMirrorView(context, isWifi: false),
            _MirrorMode.adbWifi => _buildAdbMirrorView(context, isWifi: true),
          },
        ),
      ],
    );
  }

  Widget _buildAdbMirrorView(BuildContext context, {required bool isWifi}) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final controller = widget.controller;
    final devices =
        isWifi ? controller.adbWifiDevices : controller.adbUsbDevices;
    final envReady = controller.adbEnv.isReady;
    final activeSerial = controller.activeAdbSerial;
    final activeIsWifi = activeSerial != null &&
        (activeSerial.contains(':') ||
            activeSerial.contains('_adb-tls-connect'));
    final showActiveBannerHere =
        controller.isAdbMirrorActive && (activeIsWifi == isWifi);
    final lockedWhileActive = controller.isAdbMirrorActive;
    final optionsEnabled = devices.isNotEmpty && !lockedWhileActive;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      children: [
        if (!envReady && !controller.adbLoading)
          Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.adbMissingTools,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        Card(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.developer_mode_rounded,
                  size: 19,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isWifi ? s.adbDevModeWifiHint : s.adbDevModeUsbHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        if (showActiveBannerHere) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    Icons.cast_connected_rounded,
                    size: 28,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.adbSessionActiveTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.adbSessionActiveBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: controller.toggleAdbPhysicalScreenPower,
                    icon: Icon(
                      controller.adbTurnScreenOff
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      size: 17,
                    ),
                    label: Text(
                      controller.adbTurnScreenOff
                          ? s.adbWakePhysicalScreen
                          : s.adbTurnOffPhysicalScreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.errorContainer,
                      foregroundColor: theme.colorScheme.onErrorContainer,
                    ),
                    onPressed: controller.stopAdbMirror,
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(s.disconnectScreen),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Everything below is locked while a screen session is actively running.
        AbsorbPointer(
          absorbing: lockedWhileActive,
          child: Opacity(
            opacity: lockedWhileActive ? 0.45 : 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Options card (100% physical screen off, audio with confirmation, always on top)
                Opacity(
                  opacity: optionsEnabled || lockedWhileActive ? 1.0 : 0.5,
                  child: Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          secondary:
                              const Icon(Icons.power_settings_new_rounded),
                          title: Text(s.adbTurnScreenOff),
                          subtitle: Text(s.adbTurnScreenOffDesc),
                          value: controller.adbTurnScreenOff,
                          onChanged: optionsEnabled
                              ? controller.setAdbTurnScreenOff
                              : null,
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          secondary: Icon(
                            controller.adbAudioEnabled
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                          ),
                          title: Text(s.adbEnableAudio),
                          subtitle: Text(s.adbEnableAudioDesc),
                          value: controller.adbAudioEnabled,
                          onChanged: optionsEnabled
                              ? (v) => _toggleAdbAudio(context, v)
                              : null,
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          secondary: const Icon(Icons.push_pin_outlined),
                          title: Text(s.adbAlwaysOnTop),
                          value: controller.adbAlwaysOnTop,
                          onChanged: optionsEnabled
                              ? controller.setAdbAlwaysOnTop
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                if (isWifi) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.adbWifiConnectTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _wifiAddressController,
                                  enabled: !lockedWhileActive,
                                  decoration: InputDecoration(
                                    labelText: s.adbWifiAddressLabel,
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  onSubmitted: (_) => controller.connectAdbWifi(
                                    _wifiAddressController.text,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              FilledButton.icon(
                                onPressed: (controller.adbLoading ||
                                        lockedWhileActive)
                                    ? null
                                    : () => controller.connectAdbWifi(
                                          _wifiAddressController.text,
                                        ),
                                icon: const Icon(Icons.link_rounded, size: 17),
                                label: Text(s.adbConnectButton),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: (envReady && !lockedWhileActive)
                                    ? () => _openQrPairingDialog(context)
                                    : null,
                                icon: const Icon(
                                  Icons.qr_code_2_rounded,
                                  size: 18,
                                ),
                                label: Text(s.adbPairQrButton),
                              ),
                              TextButton.icon(
                                onPressed: lockedWhileActive
                                    ? null
                                    : () => setState(
                                          () => _showPairWifi = !_showPairWifi,
                                        ),
                                icon: Icon(
                                  _showPairWifi
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 18,
                                ),
                                label: Text(s.adbPairWifiToggle),
                              ),
                            ],
                          ),
                          if (_showPairWifi) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _pairAddressController,
                                    enabled: !lockedWhileActive,
                                    decoration: InputDecoration(
                                      labelText: s.adbWifiAddressLabel,
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _pairCodeController,
                                    enabled: !lockedWhileActive,
                                    decoration: InputDecoration(
                                      labelText: s.adbPairCodeLabel,
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    keyboardType: TextInputType.number,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: (controller.adbLoading ||
                                          lockedWhileActive)
                                      ? null
                                      : () => controller.pairAdbWifi(
                                            _pairAddressController.text,
                                            _pairCodeController.text,
                                          ),
                                  child: Text(s.adbPairButton),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                if (devices.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Icon(
                            isWifi
                                ? Icons.wifi_off_rounded
                                : Icons.usb_off_rounded,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              isWifi ? s.adbNoWifiDevices : s.adbNoUsbDevices,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...devices.map(
                    (dev) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                dev.isWifi
                                    ? Icons.smartphone_rounded
                                    : Icons.usb_rounded,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dev.displayName,
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      dev.isWifi
                                          ? 'ADB Wi-Fi · 60 FPS'
                                          : 'ADB USB · 60 FPS',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!dev.isWifi) ...[
                                OutlinedButton.icon(
                                  onPressed: (controller.adbLoading ||
                                          lockedWhileActive)
                                      ? null
                                      : () async {
                                          final ok = await controller
                                              .enableAdbWifiFromUsb(dev.serial);
                                          if (ok && mounted) {
                                            _selectMode(_MirrorMode.adbWifi);
                                          }
                                        },
                                  icon: const Icon(
                                    Icons.wifi_tethering_rounded,
                                    size: 16,
                                  ),
                                  label: Text(s.adbEnableWifiFromUsb),
                                ),
                                const SizedBox(width: 8),
                              ] else ...[
                                IconButton(
                                  tooltip: s.disconnectScreen,
                                  onPressed: lockedWhileActive
                                      ? null
                                      : () => controller
                                          .disconnectAdbWifi(dev.serial),
                                  icon: const Icon(
                                    Icons.link_off_rounded,
                                    size: 19,
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              FilledButton.icon(
                                onPressed: (envReady && !lockedWhileActive)
                                    ? () => controller.startAdbMirror(dev)
                                    : null,
                                icon: const Icon(
                                  Icons.screen_share_outlined,
                                  size: 17,
                                ),
                                label: Text(s.adbOpenScreen),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLanMirrorView(BuildContext context) {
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Card(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.lanMirrorTempHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
                    backgroundColor: theme.colorScheme.errorContainer,
                    foregroundColor: theme.colorScheme.onErrorContainer,
                  ),
                  onPressed: widget.controller.stopMirrorSession,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(s.disconnectScreen),
                )
              else
                FilledButton.icon(
                  onPressed: (target != null && !widget.controller.isAdbMirrorActive)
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
                                onPressed: () => _toggleLanAudio(context),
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
                                          ? Colors.white
                                              .withValues(alpha: 0.18)
                                          : Colors.black
                                              .withValues(alpha: 0.2),
                                      width: 3,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.28),
                                        blurRadius: 24,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final w = constraints.maxWidth
                                          .clamp(1.0, 9999.0);
                                      final h = constraints.maxHeight
                                          .clamp(1.0, 9999.0);
                                      return Listener(
                                        behavior: HitTestBehavior.opaque,
                                        onPointerSignal: (event) {
                                          if (event is PointerScrollEvent &&
                                              isActive) {
                                            final dy = event.scrollDelta.dy;
                                            if (dy.abs() > 2) {
                                              final startY =
                                                  dy > 0 ? 0.68 : 0.32;
                                              final endY =
                                                  dy > 0 ? 0.32 : 0.68;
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
                                          if (!isActive ||
                                              _dragStartNorm == null) {
                                            return;
                                          }
                                          final endNorm = Offset(
                                            (event.localPosition.dx / w)
                                                .clamp(0.0, 1.0),
                                            (event.localPosition.dy / h)
                                                .clamp(0.0, 1.0),
                                          );
                                          final dist =
                                              (endNorm - _dragStartNorm!)
                                                  .distance;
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
                                        .sendRemoteGlobalAction(
                                            'notifications'),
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
                                    active:
                                        widget.controller.mirrorAudioEnabled,
                                    onPressed: () => _toggleLanAudio(context),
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
                                    active:
                                        widget.controller.mirrorScreenDimmed,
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

class _AdbQrPairingDialog extends StatefulWidget {
  const _AdbQrPairingDialog({required this.controller});

  final SharingController controller;

  @override
  State<_AdbQrPairingDialog> createState() => _AdbQrPairingDialogState();
}

class _AdbQrPairingDialogState extends State<_AdbQrPairingDialog> {
  late final AdbQrPairingSession _session;
  Timer? _pollTimer;
  bool _polling = false;
  String _stage = 'waiting'; // waiting | pairing | connecting

  @override
  void initState() {
    super.initState();
    _session = widget.controller.createAdbQrSession();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_polling || !mounted) return;
    _polling = true;
    try {
      final result = await widget.controller.pollAdbQrPairing(
        _session,
        onStage: (stage) {
          if (mounted) {
            setState(() => _stage = stage);
          }
        },
      );
      if (result != null && mounted) {
        _pollTimer?.cancel();
        Navigator.of(context).pop();
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final statusText = switch (_stage) {
      'pairing' => s.adbQrPairing,
      'connecting' => s.adbQrConnecting,
      _ => s.adbQrWaiting,
    };

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.qr_code_2_rounded, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.adbQrDialogTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SizedBox(
                  width: 210,
                  height: 210,
                  child: QrImageView(
                    data: _session.qrPayload,
                    version: QrVersions.auto,
                    size: 210,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                s.adbQrDialogHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    statusText,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(s.cancel),
                ),
              ),
            ],
          ),
        ),
      ),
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
