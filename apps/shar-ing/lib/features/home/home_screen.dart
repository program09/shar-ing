import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/bridge/sharing_controller.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/macos_glass.dart';
import '../discovery/discovery_tab.dart';
import '../media_gallery/media_gallery_tab.dart';
import '../pairing/pairing_dialog.dart';
import '../screen_mirror/screen_mirror_tab.dart';
import '../settings/settings_tab.dart';
import '../transfer/incoming_offer_dialog.dart';
import '../transfer/transfers_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final SharingController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  String? _targetDeviceId;
  bool _pairingDialogOpen = false;
  bool _offerDialogOpen = false;
  bool _mirrorDialogOpen = false;
  int _lastDropCounter = 0;
  String? _toastMessage;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _showCompactToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (widget.controller.dropEventCounter != _lastDropCounter) {
      _lastDropCounter = widget.controller.dropEventCounter;
      _selectedIndex = 1;
    }

    final banner = widget.controller.bannerMessage;
    if (banner != null) {
      widget.controller.clearBanner();
      _showCompactToast(banner);
    } else {
      setState(() {});
    }

    final pairing = widget.controller.pendingPairing;
    if (pairing != null && !_pairingDialogOpen) {
      _pairingDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => PairingDialog(
            prompt: pairing,
            onAccept: () {
              Navigator.of(ctx).pop();
              widget.controller.respondToPairing(true);
            },
            onReject: () {
              Navigator.of(ctx).pop();
              if (pairing.isIncoming) {
                widget.controller.respondToPairing(false);
              }
            },
          ),
        );
        _pairingDialogOpen = false;
      });
    }

    final offer = widget.controller.pendingOffer;
    if (offer != null && !_offerDialogOpen) {
      _offerDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => IncomingOfferDialog(
            offer: offer,
            onAccept: () {
              Navigator.of(ctx).pop();
              widget.controller.respondToOffer(true);
              setState(() => _selectedIndex = 2);
            },
            onReject: () {
              Navigator.of(ctx).pop();
              widget.controller.respondToOffer(false);
            },
          ),
        );
        _offerDialogOpen = false;
      });
    }

    final mirrorReq = widget.controller.pendingMirror;
    if (mirrorReq != null && !_mirrorDialogOpen) {
      _mirrorDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final s = AppStrings.of(context);
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.screen_share_outlined, size: 36),
            title: Text(s.incomingMirrorTitle),
            content: Text(s.incomingMirrorBody(mirrorReq.requesterDeviceName)),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  widget.controller.respondToMirrorRequest(false);
                },
                child: Text(s.reject),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  widget.controller.respondToMirrorRequest(true);
                },
                icon: const Icon(Icons.check),
                label: Text(s.allow),
              ),
            ],
          ),
        );
        _mirrorDialogOpen = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final isMac = Platform.isMacOS;
    final sectionTitles = isMac
        ? [s.devices, s.files, s.transfers, s.screenMirror, s.settings]
        : [s.devices, s.files, s.transfers, s.settings];
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final activeCount = widget.controller.activeTransfers.length;

    final pages = [
      DiscoveryTab(
        controller: widget.controller,
        onSelectDeviceForSend: (device) {
          setState(() {
            _targetDeviceId = device.deviceId;
            _selectedIndex = 1;
          });
        },
      ),
      MediaGalleryTab(
        controller: widget.controller,
        initialTargetDeviceId: _targetDeviceId,
      ),
      TransfersTab(controller: widget.controller),
      if (isMac) ScreenMirrorTab(controller: widget.controller),
      SettingsTab(controller: widget.controller),
    ];
    final safeIndex = _selectedIndex.clamp(0, pages.length - 1);

    Widget body = pages[safeIndex];
    if (widget.controller.startupError != null) {
      body = Column(
        children: [
          MaterialBanner(
            content: Text(
              '${s.connectionUnavailable}: ${widget.controller.startupError}',
            ),
            actions: [
              TextButton(
                onPressed: widget.controller.initialize,
                child: Text(s.retry),
              ),
            ],
          ),
          Expanded(child: body),
        ],
      );
    }

    Widget dropOverlay() => Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: Theme.of(context)
              .colorScheme
              .primaryContainer
              .withValues(alpha: 0.72),
          child: Center(
            child: LiquidGlassSurface(
              borderRadius: 24,
              blurSigma: 28,
              padding: const EdgeInsets.symmetric(
                horizontal: 36,
                vertical: 28,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.file_upload_outlined,
                    size: 52,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.dropOverlayTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.dropOverlaySubtitle,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Widget compactToastOverlay() {
      final msg = _toastMessage;
      if (msg == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      return Positioned(
        top: isMac ? 62 : 12,
        right: 16,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Material(
            color: Colors.transparent,
            child: AnimatedOpacity(
              opacity: 1,
              duration: const Duration(milliseconds: 180),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF2C2C2E).withValues(alpha: 0.94)
                      : const Color(0xFFFFFFFF).withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.10),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        msg,
                        style: theme.textTheme.bodySmall,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        _toastTimer?.cancel();
                        setState(() => _toastMessage = null);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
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

    if (isMac) {
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            Row(
              children: [
                MacOsFinderSidebar(
                  selectedIndex: _selectedIndex,
                  onSelectIndex: (i) => setState(() => _selectedIndex = i),
                  controller: widget.controller,
                  onQuickSelectDevice: (deviceId) {
                    setState(() {
                      _targetDeviceId = deviceId;
                      _selectedIndex = 1;
                    });
                  },
                ),
                Expanded(
                  child: Container(
                    color: theme.colorScheme.surface,
                    child: Column(
                      children: [
                        // Native macOS unified toolbar aligned with traffic lights
                        Container(
                          height: 52,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF232325)
                                : const Color(0xFFFAFAFC),
                            border: Border(
                              bottom: BorderSide(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.08),
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(
                                sectionTitles[safeIndex],
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              if (_selectedIndex == 0)
                                IconButton(
                                  tooltip: s.searchNearbyTooltip,
                                  onPressed: widget.controller.rescanNetwork,
                                  icon: const Icon(Icons.refresh, size: 19),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.black.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.wifi_tethering,
                                      size: 14,
                                      color: theme.colorScheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      s.localNetwork,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(child: body),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (widget.controller.isDraggingFiles) dropOverlay(),
            compactToastOverlay(),
          ],
        ),
      );
    }

    // Android / Mobile Material 3 layout
    final destinations = [
      NavigationDestination(
        icon: const Icon(Icons.devices_outlined),
        selectedIcon: const Icon(Icons.devices),
        label: s.devices,
      ),
      NavigationDestination(
        icon: const Icon(Icons.folder_copy_outlined),
        selectedIcon: const Icon(Icons.folder_copy),
        label: s.files,
      ),
      NavigationDestination(
        icon: Badge(
          isLabelVisible: activeCount > 0,
          label: Text('$activeCount'),
          child: const Icon(Icons.swap_vert_outlined),
        ),
        selectedIcon: Badge(
          isLabelVisible: activeCount > 0,
          label: Text('$activeCount'),
          child: const Icon(Icons.swap_vert),
        ),
        label: s.transfers,
      ),
      NavigationDestination(
        icon: const Icon(Icons.settings_outlined),
        selectedIcon: const Icon(Icons.settings),
        label: s.settings,
      ),
    ];

    final Widget mainContent = isWide
        ? Row(
            children: [
              NavigationRail(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (i) =>
                    setState(() => _selectedIndex = i),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(Icons.devices_outlined),
                    selectedIcon: const Icon(Icons.devices),
                    label: Text(s.devices),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.folder_copy_outlined),
                    selectedIcon: const Icon(Icons.folder_copy),
                    label: Text(s.files),
                  ),
                  NavigationRailDestination(
                    icon: Badge(
                      isLabelVisible: activeCount > 0,
                      label: Text('$activeCount'),
                      child: const Icon(Icons.swap_vert_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: activeCount > 0,
                      label: Text('$activeCount'),
                      child: const Icon(Icons.swap_vert),
                    ),
                    label: Text(s.transfers),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.settings_outlined),
                    selectedIcon: const Icon(Icons.settings),
                    label: Text(s.settings),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          )
        : body;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.bolt_rounded),
            SizedBox(width: 8),
            Text(
              'SHAR-ING',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          mainContent,
          if (widget.controller.isDraggingFiles) dropOverlay(),
          compactToastOverlay(),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              destinations: destinations,
            ),
    );
  }
}
