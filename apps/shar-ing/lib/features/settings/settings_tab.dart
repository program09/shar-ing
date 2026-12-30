import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/bridge/engine_models.dart';
import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.controller});

  final SharingController controller;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> with WidgetsBindingObserver {
  final TextEditingController _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _nameController.text = widget.controller.status?.deviceName ?? '';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.refreshStoragePermission();
    }
  }

  @override
  void didUpdateWidget(covariant SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentName = widget.controller.status?.deviceName ?? '';
    if (_nameController.text.isEmpty && currentName.isNotEmpty) {
      _nameController.text = currentName;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _confirmUnpair(String deviceId, String deviceName) async {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.link_off, size: 32, color: theme.colorScheme.error),
        title: Text(s.confirmUnpairTitle),
        content: Text(s.confirmUnpairBody(deviceName)),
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
      await widget.controller.unpairDevice(deviceId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final status = widget.controller.status;
    final paired = widget.controller.pairedDevices;
    final isAndroid = Platform.isAndroid;
    final hasStorageAccess = widget.controller.hasExternalStorageAccess;
    final publicPaths = widget.controller.androidPublicPaths;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          s.appearanceAndLanguage,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.theme,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: const Icon(Icons.brightness_auto, size: 17),
                      label: Text(s.themeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: const Icon(Icons.light_mode_outlined, size: 17),
                      label: Text(s.themeLight),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: const Icon(Icons.dark_mode_outlined, size: 17),
                      label: Text(s.themeDark),
                    ),
                  ],
                  selected: {widget.controller.themeMode},
                  onSelectionChanged: (values) =>
                      widget.controller.setThemeMode(values.first),
                ),
                const SizedBox(height: 16),
                Text(
                  s.language,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'system',
                      icon: const Icon(Icons.translate, size: 17),
                      label: Text(s.languageSystem),
                    ),
                    const ButtonSegment(
                      value: 'es',
                      label: Text('Español'),
                    ),
                    const ButtonSegment(
                      value: 'en',
                      label: Text('English'),
                    ),
                  ],
                  selected: {widget.controller.localeCode},
                  onSelectionChanged: (values) =>
                      widget.controller.setLocaleCode(values.first),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.deviceIdentity,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: s.visibleNameLabel,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: () => widget.controller
                          .updateDeviceName(_nameController.text),
                      child: Text(s.save),
                    ),
                  ],
                ),
                if (status != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${s.securityCode}: ${shortFingerprint(status.certFingerprint)}',
                    style: theme.textTheme.bodySmall?.copyWith(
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
        Text(
          s.receivingFiles,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.bolt_outlined),
            title: Text(s.autoAcceptTitle),
            subtitle: Text(s.autoAcceptSubtitle),
            value: widget.controller.autoAcceptTransfers,
            onChanged: widget.controller.setAutoAcceptTransfers,
          ),
        ),
        if (isAndroid) ...[
          const SizedBox(height: 20),
          Text(
            s.remoteControlSection,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: widget.controller.isAccessibilityEnabled
                ? null
                : theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
            child: ListTile(
              leading: Icon(
                widget.controller.isAccessibilityEnabled
                    ? Icons.touch_app_rounded
                    : Icons.accessibility_new_rounded,
                color: widget.controller.isAccessibilityEnabled
                    ? const Color(0xFF34C759)
                    : theme.colorScheme.primary,
              ),
              title: Text(
                widget.controller.isAccessibilityEnabled
                    ? s.accessibilityActive
                    : s.accessibilityRequired,
              ),
              subtitle: Text(
                widget.controller.isAccessibilityEnabled
                    ? s.accessibilityActiveDesc
                    : s.accessibilityRequiredDesc,
              ),
              trailing: widget.controller.isAccessibilityEnabled
                  ? null
                  : FilledButton(
                      onPressed: widget.controller.openAccessibilitySettings,
                      child: Text(s.enable),
                    ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          s.destinationFolder,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (isAndroid) ...[
          Card(
            color: hasStorageAccess
                ? null
                : theme.colorScheme.errorContainer.withValues(alpha: 0.45),
            child: ListTile(
              leading: Icon(
                hasStorageAccess
                    ? Icons.verified_outlined
                    : Icons.folder_off_outlined,
                color: hasStorageAccess
                    ? const Color(0xFF34C759)
                    : theme.colorScheme.error,
              ),
              title: Text(
                hasStorageAccess
                    ? s.externalStorageActive
                    : s.externalStorageRequired,
              ),
              subtitle: Text(
                hasStorageAccess
                    ? s.externalStorageActiveDesc
                    : s.externalStorageRequiredDesc,
              ),
              trailing: hasStorageAccess
                  ? null
                  : FilledButton(
                      onPressed: widget.controller.requestExternalStorageAccess,
                      child: Text(s.enable),
                    ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(s.saveReceivedIn),
                subtitle: Text(status?.downloadDir ?? s.defaultFolder),
                trailing: OutlinedButton(
                  onPressed: widget.controller.chooseDownloadDirectory,
                  child: Text(s.change),
                ),
              ),
              if (isAndroid && publicPaths.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: publicPaths.entries.map((entry) {
                      final isSelected = status?.downloadDir == entry.value;
                      return ChoiceChip(
                        label: Text(entry.key),
                        selected: isSelected,
                        onSelected: (_) =>
                            widget.controller.setDownloadDirectory(entry.value),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.pairedDevicesTitle(paired.length),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (paired.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                s.noPairedDevices,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          ...paired.map(
            (d) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                    d.platform == 'macos'
                        ? Icons.laptop_mac
                        : Icons.phone_android,
                  ),
                  title: Text(d.deviceName),
                  subtitle: Text(
                    '${s.securityCode}: ${shortFingerprint(d.certFingerprint)}',
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                  trailing: TextButton.icon(
                    onPressed: () =>
                        _confirmUnpair(d.deviceId, d.deviceName),
                    icon: const Icon(Icons.link_off),
                    label: Text(s.unpair),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.privacyTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(s.privacyBullets),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
