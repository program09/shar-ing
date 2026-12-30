import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../bridge/sharing_controller.dart';
import '../l10n/app_strings.dart';

/// Translucent Liquid Glass overlay container (used for drag-and-drop overlay, pills, etc.).
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 18,
    this.blurSigma = 24,
    this.padding,
    this.opacityLight = 0.78,
    this.opacityDark = 0.62,
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final double opacityLight;
  final double opacityDark;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? const Color(0xFF242426).withValues(alpha: opacityDark)
        : const Color(0xFFF6F6F8).withValues(alpha: opacityLight);
    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.85);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: rimColor, width: 0.8),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Native macOS Finder-style translucent Liquid Glass sidebar.
/// Sits cleanly under the macOS traffic-light window controls without overlapping them.
class MacOsFinderSidebar extends StatelessWidget {
  const MacOsFinderSidebar({
    super.key,
    required this.selectedIndex,
    required this.onSelectIndex,
    required this.controller,
    required this.onQuickSelectDevice,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final SharingController controller;
  final ValueChanged<String> onQuickSelectDevice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final discovered = controller.discoveredDevices;
    final paired = controller.pairedDevices;
    final activeCount = controller.activeTransfers.length;
    final selectedMediaCount = controller.selectedMedia.length;

    final sidebarTint = isDark
        ? const Color(0xFF232326).withValues(alpha: 0.68)
        : const Color(0xFFF4F4F6).withValues(alpha: 0.72);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    return SizedBox(
      width: 232,
      child: Container(
        decoration: BoxDecoration(
          color: sidebarTint,
          border: Border(right: BorderSide(color: dividerColor, width: 1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Dedicated safe area for macOS unified titlebar traffic lights
            const SizedBox(height: 52),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'SHAR-ING',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: controller.status?.running == true
                          ? const Color(0xFF34C759)
                          : const Color(0xFFFF9500),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _SidebarSectionLabel(label: s.favorites, isDark: isDark),
                  const SizedBox(height: 4),
                  _SidebarNavItem(
                    icon: Icons.devices_rounded,
                    label: s.devices,
                    selected: selectedIndex == 0,
                    badgeText:
                        discovered.isNotEmpty ? '${discovered.length}' : null,
                    onTap: () => onSelectIndex(0),
                  ),
                  _SidebarNavItem(
                    icon: Icons.folder_copy_rounded,
                    label: s.files,
                    selected: selectedIndex == 1,
                    badgeText:
                        selectedMediaCount > 0 ? '$selectedMediaCount' : null,
                    onTap: () => onSelectIndex(1),
                  ),
                  _SidebarNavItem(
                    icon: Icons.swap_vert_circle_outlined,
                    label: s.transfers,
                    selected: selectedIndex == 2,
                    badgeText: activeCount > 0 ? '$activeCount' : null,
                    badgeAccent: activeCount > 0,
                    onTap: () => onSelectIndex(2),
                  ),
                  _SidebarNavItem(
                    icon: Icons.phonelink_rounded,
                    label: s.screenMirror,
                    selected: selectedIndex == 3,
                    badgeText: controller.isMirrorActive ? '●' : null,
                    badgeAccent: controller.isMirrorActive,
                    onTap: () => onSelectIndex(3),
                  ),
                  _SidebarNavItem(
                    icon: Icons.tune_rounded,
                    label: s.settings,
                    selected: selectedIndex == 4,
                    onTap: () => onSelectIndex(4),
                  ),
                  const SizedBox(height: 18),
                  _SidebarSectionLabel(
                    label: s.devices,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 4),
                  if (discovered.isEmpty && paired.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        s.searchingWifi,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else ...[
                    ...discovered.map((d) {
                      final isPaired = controller.isDevicePaired(d.deviceId);
                      return _SidebarDeviceItem(
                        name: d.deviceName,
                        isMac: d.platform == 'macos',
                        online: true,
                        paired: isPaired,
                        onTap: () {
                          if (isPaired) {
                            onQuickSelectDevice(d.deviceId);
                          } else {
                            onSelectIndex(0);
                          }
                        },
                      );
                    }),
                    ...paired
                        .where(
                          (p) =>
                              !discovered.any((d) => d.deviceId == p.deviceId),
                        )
                        .map(
                          (p) => _SidebarDeviceItem(
                            name: p.deviceName,
                            isMac: p.platform == 'macos',
                            online: false,
                            paired: true,
                            onTap: () => onSelectIndex(0),
                          ),
                        ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        controller.status?.deviceName ?? 'Mac',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      s.encrypted,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarSectionLabel extends StatelessWidget {
  const _SidebarSectionLabel({required this.label, required this.isDark});

  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isDark
              ? Colors.white.withValues(alpha: 0.45)
              : Colors.black.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeText,
    this.badgeAccent = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badgeText;
  final bool badgeAccent;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Color bgColor = Colors.transparent;
    if (widget.selected) {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08);
    } else if (_hovered) {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.07)
          : Colors.black.withValues(alpha: 0.04);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: 17,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        fontWeight:
                            widget.selected ? FontWeight.w600 : FontWeight.w400,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  if (widget.badgeText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: widget.badgeAccent
                            ? theme.colorScheme.primary
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.07)),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        widget.badgeText!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: widget.badgeAccent
                              ? Colors.white
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarDeviceItem extends StatefulWidget {
  const _SidebarDeviceItem({
    required this.name,
    required this.isMac,
    required this.online,
    required this.paired,
    required this.onTap,
  });

  final String name;
  final bool isMac;
  final bool online;
  final bool paired;
  final VoidCallback onTap;

  @override
  State<_SidebarDeviceItem> createState() => _SidebarDeviceItemState();
}

class _SidebarDeviceItemState extends State<_SidebarDeviceItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            decoration: BoxDecoration(
              color: _hovered
                  ? (isDark
                      ? Colors.white.withValues(alpha: 0.07)
                      : Colors.black.withValues(alpha: 0.04))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  widget.isMac ? Icons.laptop_mac : Icons.phone_android,
                  size: 16,
                  color: widget.online
                      ? theme.colorScheme.onSurface.withValues(alpha: 0.72)
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.name,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: widget.online
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.online
                        ? (widget.paired
                            ? const Color(0xFF34C759)
                            : const Color(0xFFFF9500))
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
