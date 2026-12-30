import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/media_gallery/media_picker_service.dart';
import '../../features/screen_mirror/adb_scrcpy_service.dart';
import '../../features/screen_mirror/android_mirror_service.dart';
import '../storage/android_storage_service.dart';
import '../storage/file_opener_service.dart';
import '../storage/history_database.dart';
import 'engine_models.dart';
import 'generated/api.dart' as rust_api;
import 'generated/frb_generated.dart';

/// Central application controller bridging Flutter UI with the Rust core engine.
class SharingController extends ChangeNotifier {
  SharingController({
    MediaPickerService? mediaPicker,
    HistoryDatabase? historyDb,
    this.enableNativeBridge = true,
  })  : _mediaPicker = mediaPicker ?? MediaPickerService(),
        _historyDb = historyDb ?? HistoryDatabase();

  final MediaPickerService _mediaPicker;
  final HistoryDatabase _historyDb;
  final AdbScrcpyService _adbScrcpy = AdbScrcpyService();
  final bool enableNativeBridge;

  static const _prefDeviceName = 'sharing_device_name';
  static const _prefDownloadDir = 'sharing_download_dir';
  static const _prefHistory = 'sharing_transfer_history';
  static const _prefAutoAccept = 'sharing_auto_accept_transfers';
  static const _prefThemeMode = 'sharing_theme_mode';
  static const _prefLocaleCode = 'sharing_locale_code';
  static const MethodChannel _dropChannel =
      MethodChannel('dev.sharing.shar_ing/drop');
  static const MethodChannel _mirrorWindowChannel =
      MethodChannel('dev.sharing.shar_ing/mirror_window');

  bool _initialized = false;
  bool _starting = false;
  String? _startupError;
  String _engineVersion = '0.1.0';
  rust_api.EngineStatusDto? _status;
  bool _autoAcceptTransfers = false;
  ThemeMode _themeMode = ThemeMode.system;
  String _localeCode = 'system'; // 'system', 'es', 'en'
  bool _hasExternalStorageAccess = true;
  bool _isDraggingFiles = false;
  int _dropEventCounter = 0;
  Map<String, String> _androidPublicPaths = {};

  List<rust_api.DiscoveredDeviceDto> _discoveredDevices = [];
  List<rust_api.PairedDeviceDto> _pairedDevices = [];
  final List<SelectedMediaItem> _selectedMedia = [];
  final Map<String, ActiveTransfer> _activeTransfers = {};
  final Map<String, List<String>> _pendingSendPaths = {};
  final Map<String, List<String>> _allSendPaths = {};
  final Map<String, ItemSendProgress> _itemProgressByPath = {};
  List<TransferHistoryEntry> _history = [];

  PendingPairingPrompt? _pendingPairing;
  PendingOfferPrompt? _pendingOffer;
  PendingMirrorPrompt? _pendingMirror;
  String? _bannerMessage;

  String? _activeMirrorSessionId;
  String? _activeMirrorDeviceName;
  bool _mirrorConnecting = false;
  bool _isMirrorDetached = false;
  bool _mirrorAudioEnabled = false;
  bool _mirrorScreenDimmed = false;
  int _mirrorWidth = 540;
  int _mirrorHeight = 1170;
  bool _isAccessibilityEnabled = false;
  final ValueNotifier<Uint8List?> mirrorFrameNotifier =
      ValueNotifier<Uint8List?>(null);

  // ADB / scrcpy mode state (macOS)
  AdbScrcpyEnvironment _adbEnv =
      const AdbScrcpyEnvironment(adbPath: null, scrcpyPath: null);
  List<AdbDevice> _adbDevices = const [];
  bool _adbLoading = false;
  bool _adbTurnScreenOff = true;
  bool _adbAudioEnabled = false;
  bool _adbAlwaysOnTop = false;
  AdbDevice? _activeAdbDevice;

  Timer? _pollTimer;
  StreamSubscription<String>? _eventSub;
  StreamSubscription<Uint8List>? _mirrorClientFrameSub;
  StreamSubscription<Uint8List>? _androidCaptureFrameSub;
  StreamSubscription<Uint8List>? _androidAudioSub;

  bool get initialized => _initialized;
  bool get starting => _starting;
  String? get startupError => _startupError;
  String get engineVersion => _engineVersion;
  rust_api.EngineStatusDto? get status => _status;
  List<rust_api.DiscoveredDeviceDto> get discoveredDevices =>
      List.unmodifiable(_discoveredDevices);
  List<rust_api.PairedDeviceDto> get pairedDevices =>
      List.unmodifiable(_pairedDevices);
  List<SelectedMediaItem> get selectedMedia =>
      List.unmodifiable(_selectedMedia);
  List<ActiveTransfer> get activeTransfers =>
      _activeTransfers.values.toList(growable: false);
  ItemSendProgress? sendProgressForPath(String path) =>
      _itemProgressByPath[path];
  bool get hasActiveSend =>
      _activeTransfers.values.any((t) => t.direction == 'send');
  List<TransferHistoryEntry> get history => List.unmodifiable(_history);
  PendingPairingPrompt? get pendingPairing => _pendingPairing;
  PendingOfferPrompt? get pendingOffer => _pendingOffer;
  PendingMirrorPrompt? get pendingMirror => _pendingMirror;
  String? get bannerMessage => _bannerMessage;
  bool get isMirrorActive =>
      _activeMirrorSessionId != null && !_mirrorConnecting;
  bool get isMirrorConnecting => _mirrorConnecting;
  bool get isMirrorDetached => _isMirrorDetached;
  bool get mirrorAudioEnabled => _mirrorAudioEnabled;
  bool get mirrorScreenDimmed => _mirrorScreenDimmed;
  String get activeMirrorDeviceName => _activeMirrorDeviceName ?? 'Android';
  AdbScrcpyEnvironment get adbEnv => _adbEnv;
  List<AdbDevice> get adbDevices => List.unmodifiable(_adbDevices);
  List<AdbDevice> get adbUsbDevices =>
      _adbDevices.where((d) => !d.isWifi && d.isReady).toList(growable: false);
  List<AdbDevice> get adbWifiDevices =>
      _adbDevices.where((d) => d.isWifi && d.isReady).toList(growable: false);
  bool get adbLoading => _adbLoading;
  bool get isAdbMirrorActive => _adbScrcpy.isRunning;
  String? get activeAdbSerial => _adbScrcpy.activeSerial;
  bool get adbTurnScreenOff => _adbTurnScreenOff;
  bool get adbAudioEnabled => _adbAudioEnabled;
  bool get adbAlwaysOnTop => _adbAlwaysOnTop;
  double get mirrorAspectRatio =>
      (_mirrorWidth > 0 && _mirrorHeight > 0)
          ? (_mirrorWidth / _mirrorHeight).clamp(0.35, 2.2)
          : (9.0 / 19.5);
  bool get isAccessibilityEnabled => _isAccessibilityEnabled;
  bool get autoAcceptTransfers => _autoAcceptTransfers;
  ThemeMode get themeMode => _themeMode;
  String get localeCode => _localeCode;
  Locale? get locale => _localeCode == 'system' ? null : Locale(_localeCode);
  bool get hasExternalStorageAccess => _hasExternalStorageAccess;
  bool get isDraggingFiles => _isDraggingFiles;
  int get dropEventCounter => _dropEventCounter;
  Map<String, String> get androidPublicPaths =>
      Map.unmodifiable(_androidPublicPaths);

  int get selectedTotalBytes =>
      _selectedMedia.fold(0, (sum, item) => sum + item.sizeBytes);

  bool isDevicePaired(String deviceId) =>
      _pairedDevices.any((d) => d.deviceId == deviceId);

  void clearBanner() {
    _bannerMessage = null;
    notifyListeners();
  }

  /// Initializes Rust FFI, loads saved preferences, starts the TLS + mDNS engine,
  /// and subscribes to real-time engine events.
  Future<void> initialize() async {
    if (_initialized || _starting) return;
    _starting = true;
    _startupError = null;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      _autoAcceptTransfers = prefs.getBool(_prefAutoAccept) ?? false;
      _themeMode = _parseThemeMode(prefs.getString(_prefThemeMode));
      _localeCode = prefs.getString(_prefLocaleCode) ?? 'system';
      if (enableNativeBridge) {
        await FileOpenerService.setMacOsWindowAppearance(
          _themeModeToString(_themeMode),
        );
      }

      if (enableNativeBridge) {
        // Migrate any legacy SharedPreferences history into SQLite once.
        final legacyHistory = prefs.getString(_prefHistory);
        if (legacyHistory != null && legacyHistory.isNotEmpty) {
          try {
            final entries = TransferHistoryEntry.decodeList(legacyHistory);
            for (final entry in entries.reversed) {
              await _historyDb.insert(entry);
            }
          } catch (_) {}
          await prefs.remove(_prefHistory);
        }
        _history = await _historyDb.list();
      }

      if (Platform.isAndroid) {
        _hasExternalStorageAccess =
            await AndroidStorageService.hasExternalStorageAccess();
        _androidPublicPaths =
            await AndroidStorageService.getPublicStoragePaths();
        _isAccessibilityEnabled =
            await AndroidMirrorService.isAccessibilityEnabled();
      }
      if (Platform.isMacOS && enableNativeBridge) {
        _setupMacOsDropHandler();
        _setupMacOsMirrorWindowHandler();
      }

      if (!enableNativeBridge) {
        _initialized = true;
        _starting = false;
        notifyListeners();
        return;
      }

      await RustLib.init();
      _engineVersion = rust_api.getEngineVersion();

      final appSupport = await getApplicationSupportDirectory();
      final storageDir = p.join(appSupport.path, 'shar-ing-state');

      final defaultDownloads = await _resolveDefaultDownloadDir();
      var downloadDir = prefs.getString(_prefDownloadDir) ?? defaultDownloads;
      if (Platform.isAndroid &&
          downloadDir.startsWith('/storage/') &&
          !_hasExternalStorageAccess) {
        downloadDir = defaultDownloads;
      }
      final defaultName = _defaultDeviceName();
      final deviceName = prefs.getString(_prefDeviceName) ?? defaultName;
      final platform = Platform.isMacOS
          ? 'macos'
          : Platform.isAndroid
              ? 'android'
              : Platform.operatingSystem;

      _status = await rust_api.startEngine(
        deviceName: deviceName,
        platform: platform,
        storageDir: storageDir,
        downloadDir: downloadDir,
        preferredPort: 49152,
      );
      await rust_api.setAutoAcceptTransfers(enabled: _autoAcceptTransfers);

      _subscribeToEvents();
      await refreshDevices();

      int ticks = 0;
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) {
          ticks++;
          // Periodically trigger an active mDNS re-query when no peers are visible yet.
          if (_discoveredDevices.isEmpty && ticks % 5 == 0) {
            rescanNetwork();
          } else {
            refreshDevices();
          }
        },
      );

      _initialized = true;
    } catch (e) {
      _startupError = e.toString();
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<String> _resolveDefaultDownloadDir() async {
    if (Platform.isMacOS) {
      try {
        final downloads = await getDownloadsDirectory();
        if (downloads != null) {
          final candidate = Directory(p.join(downloads.path, 'SHAR-ING'));
          await candidate.create(recursive: true);
          return candidate.path;
        }
      } catch (_) {
        // Fallback to sandboxed app documents directory if Downloads is restricted.
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final fallback = Directory(p.join(docs.path, 'SHAR-ING'));
    await fallback.create(recursive: true);
    return fallback.path;
  }

  String _defaultDeviceName() {
    final host = Platform.localHostname.replaceAll('.local', '').trim();
    if (host.isNotEmpty &&
        host.toLowerCase() != 'localhost' &&
        host != '127.0.0.1') {
      return host;
    }
    return Platform.isMacOS ? 'MacBook' : 'Android';
  }

  void _subscribeToEvents() {
    _eventSub?.cancel();
    _eventSub = rust_api.subscribeEngineEvents().listen(
      _handleRawEvent,
      onError: (Object err) {
        _bannerMessage = 'Error en eventos del motor: $err';
        notifyListeners();
      },
    );
  }

  void _handleRawEvent(String rawJson) {
    try {
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      final kind = map['kind'] as String? ?? '';
      switch (kind) {
        case 'pairing_code_generated':
          _pendingPairing = PendingPairingPrompt(
            sessionId: map['session_id'] as String? ?? '',
            peerDeviceId: map['peer_device_id'] as String? ?? '',
            peerDeviceName: map['peer_device_name'] as String? ?? 'Dispositivo',
            verificationCode: map['verification_code'] as String? ?? '',
            isIncoming: map['is_incoming'] as bool? ?? false,
          );
          notifyListeners();
          break;

        case 'pairing_completed':
          final accepted = map['accepted'] as bool? ?? false;
          final name = map['device_name'] as String? ?? 'Dispositivo';
          final reason = map['reason'] as String?;
          _pendingPairing = null;
          _bannerMessage = accepted
              ? 'Emparejado correctamente con $name.'
              : 'Emparejamiento rechazado (${reason ?? 'cancelado'}).';
          refreshDevices();
          notifyListeners();
          break;

        case 'device_unpaired':
          final name = map['device_name'] as String? ?? 'Dispositivo';
          _bannerMessage = '$name fue desemparejado.';
          refreshDevices();
          notifyListeners();
          break;

        case 'incoming_offer':
          final itemsRaw = (map['items'] as List<dynamic>? ?? [])
              .map(
                (e) =>
                    IncomingOfferItemInfo.fromJson(e as Map<String, dynamic>),
              )
              .toList();
          _pendingOffer = PendingOfferPrompt(
            transferId: map['transfer_id'] as String? ?? '',
            senderDeviceId: map['sender_device_id'] as String? ?? '',
            senderDeviceName:
                map['sender_device_name'] as String? ?? 'Dispositivo',
            items: itemsRaw,
            totalBytes: (map['total_bytes'] as num?)?.toInt() ?? 0,
          );
          notifyListeners();
          break;

        case 'transfer_progress':
          final transferId = map['transfer_id'] as String? ?? '';
          final direction = map['direction'] as String? ?? 'send';
          final fileName = map['file_name'] as String? ?? '';
          final bytesTransferred =
              (map['bytes_transferred'] as num?)?.toInt() ?? 0;
          final totalBytes = (map['total_bytes'] as num?)?.toInt() ?? 0;
          final speedBytesPerSec =
              (map['speed_bytes_per_sec'] as num?)?.toInt() ?? 0;

          _activeTransfers[transferId] = ActiveTransfer(
            transferId: transferId,
            direction: direction,
            fileName: fileName,
            bytesTransferred: bytesTransferred,
            totalBytes: totalBytes,
            speedBytesPerSec: speedBytesPerSec,
          );

          if (direction == 'send') {
            _updatePerItemSendProgress(
              transferId: transferId,
              fileName: fileName,
              bytesTransferred: bytesTransferred,
              totalBytes: totalBytes,
              speedBytesPerSec: speedBytesPerSec,
            );
          }
          notifyListeners();
          break;

        case 'transfer_completed':
          final transferId = map['transfer_id'] as String? ?? '';
          _activeTransfers.remove(transferId);
          final direction = map['direction'] as String? ?? 'send';
          List<String> sentArchivePaths = const [];
          if (direction == 'send') {
            final remaining = _pendingSendPaths.remove(transferId);
            if (remaining != null && remaining.isNotEmpty) {
              final sentSet = remaining.toSet();
              _selectedMedia
                  .removeWhere((item) => sentSet.contains(item.path));
              for (final path in remaining) {
                _itemProgressByPath.remove(path);
              }
            }
            sentArchivePaths = _allSendPaths.remove(transferId) ?? const [];
          }
          final peerName = map['peer_device_name'] as String? ?? 'Dispositivo';
          final fileCount = (map['file_count'] as num?)?.toInt() ?? 0;
          final totalBytes = (map['total_bytes'] as num?)?.toInt() ?? 0;
          final verified = map['verified'] as bool? ?? false;
          final savedPaths = (map['saved_paths'] as List<dynamic>? ?? [])
              .map((e) => e.toString())
              .toList();

          if (direction == 'receive' && savedPaths.isNotEmpty) {
            AndroidStorageService.scanMediaFiles(savedPaths);
          }

          final effectivePaths =
              direction == 'receive' ? savedPaths : sentArchivePaths;
          String? baseDir;
          List<String> relativePaths = const [];
          if (effectivePaths.isNotEmpty) {
            baseDir = direction == 'receive'
                ? (_status?.downloadDir ?? p.dirname(effectivePaths.first))
                : p.dirname(effectivePaths.first);
            relativePaths = effectivePaths.map((absPath) {
              try {
                return p.relative(absPath, from: baseDir);
              } catch (_) {
                return p.basename(absPath);
              }
            }).toList();
          }

          _recordHistory(
            TransferHistoryEntry(
              transferId: transferId,
              direction: direction,
              peerDeviceName: peerName,
              fileCount: fileCount,
              totalBytes: totalBytes,
              verified: verified,
              succeeded: true,
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              baseDir: baseDir,
              relativePaths: relativePaths,
              savedPaths: effectivePaths,
            ),
          );
          _bannerMessage = direction == 'receive'
              ? 'Recibidos $fileCount archivo(s) de $peerName.'
              : 'Enviados $fileCount archivo(s) a $peerName.';
          notifyListeners();
          break;

        case 'transfer_failed':
          final transferId = map['transfer_id'] as String? ?? '';
          _activeTransfers.remove(transferId);
          _allSendPaths.remove(transferId);
          final failedPaths = _pendingSendPaths.remove(transferId);
          if (failedPaths != null) {
            for (final path in failedPaths) {
              _itemProgressByPath.remove(path);
            }
          }
          final direction = map['direction'] as String? ?? 'send';
          final message = map['message'] as String? ?? 'Error desconocido';
          _recordHistory(
            TransferHistoryEntry(
              transferId: transferId,
              direction: direction,
              peerDeviceName: 'Transferencia',
              fileCount: 0,
              totalBytes: 0,
              verified: false,
              succeeded: false,
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              errorMessage: message,
            ),
          );
          _bannerMessage = 'Transferencia detenida: $message';
          notifyListeners();
          break;

        case 'incoming_mirror_request':
          _pendingMirror = PendingMirrorPrompt(
            sessionId: map['session_id'] as String? ?? '',
            requesterDeviceId: map['requester_device_id'] as String? ?? '',
            requesterDeviceName:
                map['requester_device_name'] as String? ?? 'Mac',
            maxWidth: (map['max_width'] as num?)?.toInt() ?? 540,
            fps: (map['fps'] as num?)?.toInt() ?? 15,
            quality: (map['quality'] as num?)?.toInt() ?? 65,
          );
          notifyListeners();
          break;

        case 'mirror_session_started':
          _activeMirrorSessionId = map['session_id'] as String? ?? '';
          _mirrorWidth = (map['width'] as num?)?.toInt() ?? 540;
          _mirrorHeight = (map['height'] as num?)?.toInt() ?? 1170;
          _mirrorConnecting = false;
          notifyListeners();
          break;

        case 'mirror_session_ended':
          final reason = map['reason'] as String?;
          _cleanupMirrorState();
          if (reason != null && reason.isNotEmpty) {
            _bannerMessage = reason;
          }
          notifyListeners();
          break;

        case 'remote_input_received':
          final action = map['action'] as Map<String, dynamic>?;
          if (action != null && Platform.isAndroid) {
            AndroidMirrorService.performRemoteAction(action).then((ok) {
              if (!ok && !_isAccessibilityEnabled) {
                _bannerMessage =
                    'Activa "SHAR-ING Remote Control" en Ajustes → Accesibilidad para controlar la pantalla.';
                notifyListeners();
              }
            });
          }
          break;
      }
    } catch (_) {
      // Ignore malformed events
    }
  }

  Future<void> _recordHistory(TransferHistoryEntry entry) async {
    if (enableNativeBridge) {
      await _historyDb.insert(entry);
      _history = await _historyDb.list();
    } else {
      _history = [entry, ..._history];
    }
    notifyListeners();
  }

  Future<void> deleteHistoryEntry(int id) async {
    if (enableNativeBridge) {
      await _historyDb.deleteById(id);
      _history = await _historyDb.list();
    } else {
      _history = _history.where((e) => e.id != id).toList();
    }
    notifyListeners();
  }

  Future<void> clearHistory() async {
    if (enableNativeBridge) {
      await _historyDb.clearAll();
    }
    _history = [];
    _bannerMessage = 'Historial local limpiado.';
    notifyListeners();
  }

  /// Resolves the current absolute path for a received file in history using its baseDir + relativePath.
  String resolveHistoryFilePath(TransferHistoryEntry entry, int index) {
    if (entry.baseDir != null &&
        entry.baseDir!.isNotEmpty &&
        index < entry.relativePaths.length) {
      final rel = entry.relativePaths[index];
      if (p.isAbsolute(rel)) return rel;
      return p.normalize(p.join(entry.baseDir!, rel));
    }
    if (index < entry.savedPaths.length) {
      return entry.savedPaths[index];
    }
    return '';
  }

  /// Returns a clean display relative path for a received file in history.
  String displayRelativePath(TransferHistoryEntry entry, int index) {
    if (index < entry.relativePaths.length &&
        entry.relativePaths[index].isNotEmpty) {
      return entry.relativePaths[index];
    }
    if (index < entry.savedPaths.length) {
      return p.basename(entry.savedPaths[index]);
    }
    return '';
  }

  Future<bool> openHistoryFile(String path) async {
    final ok = await FileOpenerService.openFile(path);
    if (!ok) {
      _bannerMessage =
          'No se pudo abrir el archivo (puede haber sido movido o eliminado).';
      notifyListeners();
    }
    return ok;
  }

  Future<bool> revealHistoryFile(String path) async {
    final ok = await FileOpenerService.revealInFolder(path);
    if (!ok) {
      _bannerMessage =
          'No se encontró el archivo en esa ubicación.';
      notifyListeners();
    }
    return ok;
  }

  Future<bool> shareHistoryFile(String path) async {
    final ok = await FileOpenerService.shareFile(path);
    if (!ok) {
      _bannerMessage =
          'No se pudo compartir el archivo (puede haber sido movido o eliminado).';
      notifyListeners();
    }
    return ok;
  }

  /// Lets the user pick the new location of a moved received file and persists the updated path in SQLite.
  Future<TransferHistoryEntry?> relocateHistoryFile(
    TransferHistoryEntry entry,
    int index,
  ) async {
    final picked = await openFile();
    if (picked == null || picked.path.isEmpty) return null;

    final newAbsPath = picked.path;
    final count = entry.relativePaths.length > entry.savedPaths.length
        ? entry.relativePaths.length
        : entry.savedPaths.length;
    final updatedSaved = List<String>.generate(
      count,
      (i) => i < entry.savedPaths.length
          ? entry.savedPaths[i]
          : resolveHistoryFilePath(entry, i),
    );
    updatedSaved[index] = newAbsPath;

    final effectiveBase = entry.baseDir ?? p.dirname(newAbsPath);
    final updatedRel = updatedSaved.map((absPath) {
      try {
        return p.relative(absPath, from: effectiveBase);
      } catch (_) {
        return absPath;
      }
    }).toList();

    if (enableNativeBridge && entry.id != null) {
      await _historyDb.updatePaths(
        id: entry.id!,
        baseDir: effectiveBase,
        relativePaths: updatedRel,
        savedPaths: updatedSaved,
      );
      _history = await _historyDb.list();
    } else {
      final updatedEntry = entry.copyWith(
        baseDir: effectiveBase,
        relativePaths: updatedRel,
        savedPaths: updatedSaved,
      );
      _history = _history
          .map((e) => e.transferId == entry.transferId ? updatedEntry : e)
          .toList();
    }

    _bannerMessage = 'Nueva ubicación guardada en el historial.';
    notifyListeners();

    return _history.firstWhere(
      (e) => e.id == entry.id && e.transferId == entry.transferId,
      orElse: () => entry.copyWith(
        baseDir: effectiveBase,
        relativePaths: updatedRel,
        savedPaths: updatedSaved,
      ),
    );
  }

  Future<void> refreshDevices() async {
    if (!enableNativeBridge) return;
    try {
      _discoveredDevices = await rust_api.listDiscoveredDevices();
      _pairedDevices = await rust_api.listPairedDevices();
      notifyListeners();
    } catch (_) {
      // Engine may not be running yet
    }
  }

  /// Actively re-announces this device and sends a fresh mDNS query on the LAN.
  Future<void> rescanNetwork() async {
    if (!enableNativeBridge) return;
    try {
      await rust_api.refreshDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await refreshDevices();
    } catch (_) {
      await refreshDevices();
    }
  }

  Future<void> pairWithDevice(rust_api.DiscoveredDeviceDto device) async {
    try {
      await rust_api.requestPairing(
        ip: device.ipAddress,
        port: device.port,
        peerDeviceId: device.deviceId,
        peerDeviceName: device.deviceName,
        peerPlatform: device.platform,
      );
      await refreshDevices();
    } catch (e) {
      _pendingPairing = null;
      _bannerMessage = 'Error al emparejar con ${device.deviceName}: $e';
      notifyListeners();
    }
  }

  Future<void> respondToPairing(bool accept) async {
    final prompt = _pendingPairing;
    if (prompt == null) return;
    _pendingPairing = null;
    notifyListeners();
    try {
      await rust_api.respondToPairing(
        sessionId: prompt.sessionId,
        accept: accept,
      );
      await refreshDevices();
    } catch (e) {
      _bannerMessage = 'No se pudo completar el emparejamiento: $e';
      notifyListeners();
    }
  }

  Future<void> unpairDevice(String deviceId) async {
    try {
      await rust_api.unpairDevice(deviceId: deviceId);
      await refreshDevices();
      _bannerMessage = 'Dispositivo desemparejado.';
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'Error al desemparejar: $e';
      notifyListeners();
    }
  }

  void _setupMacOsDropHandler() {
    _dropChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'dragEntered':
          if (!_isDraggingFiles) {
            _isDraggingFiles = true;
            notifyListeners();
          }
          break;
        case 'dragExited':
          if (_isDraggingFiles) {
            _isDraggingFiles = false;
            notifyListeners();
          }
          break;
        case 'filesDropped':
          _isDraggingFiles = false;
          final raw = call.arguments as List<dynamic>? ?? const [];
          final paths = raw.map((e) => e.toString()).toList();
          await addDroppedFiles(paths);
          break;
      }
    });
  }

  Future<void> addDroppedFiles(List<String> paths) async {
    if (paths.isEmpty) {
      notifyListeners();
      return;
    }
    try {
      final result = await _mediaPicker.validatePaths(paths);
      int added = 0;
      for (final item in result.items) {
        if (!_selectedMedia.any((existing) => existing.path == item.path)) {
          _selectedMedia.add(item);
          added++;
        }
      }
      if (added > 0) {
        _dropEventCounter++;
      }
      final messages = <String>[];
      if (added > 0) {
        messages.add('Añadido(s) $added elemento(s) por arrastrar y soltar.');
      }
      if (result.warnings.isNotEmpty) {
        messages.addAll(result.warnings);
      }
      if (messages.isNotEmpty) {
        _bannerMessage = messages.join('\n');
      }
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'Error al procesar archivos arrastrados: $e';
      notifyListeners();
    }
  }

  Future<void> pickAnyFiles() async {
    try {
      final result = await _mediaPicker.pickAnyFiles();
      _appendPickedResult(result);
    } catch (e) {
      _bannerMessage = 'Error al seleccionar archivos: $e';
      notifyListeners();
    }
  }

  Future<void> pickDocuments() async {
    try {
      final result = await _mediaPicker.pickDocuments();
      _appendPickedResult(result);
    } catch (e) {
      _bannerMessage = 'Error al seleccionar documentos: $e';
      notifyListeners();
    }
  }

  Future<void> pickAudio() async {
    try {
      final result = await _mediaPicker.pickAudio();
      _appendPickedResult(result);
    } catch (e) {
      _bannerMessage = 'Error al seleccionar audio: $e';
      notifyListeners();
    }
  }

  Future<void> pickMedia({bool photosOnly = false, bool videosOnly = false}) async {
    try {
      final result = await _mediaPicker.pickMedia(
        photosOnly: photosOnly,
        videosOnly: videosOnly,
      );
      _appendPickedResult(result);
    } catch (e) {
      _bannerMessage = 'Error al seleccionar medios: $e';
      notifyListeners();
    }
  }

  void _appendPickedResult(MediaPickResult result) {
    for (final item in result.items) {
      if (!_selectedMedia.any((existing) => existing.path == item.path)) {
        _selectedMedia.add(item);
      }
    }
    if (result.warnings.isNotEmpty) {
      _bannerMessage = result.warnings.join('\n');
    }
    notifyListeners();
  }

  void removeSelectedMedia(String path) {
    _selectedMedia.removeWhere((item) => item.path == path);
    notifyListeners();
  }

  void clearSelectedMedia() {
    _selectedMedia.clear();
    notifyListeners();
  }

  Future<void> sendSelectedMediaTo(rust_api.DiscoveredDeviceDto device) async {
    if (_selectedMedia.isEmpty) {
      _bannerMessage = 'Selecciona al menos una foto o vídeo primero.';
      notifyListeners();
      return;
    }
    if (!isDevicePaired(device.deviceId)) {
      _bannerMessage =
          'Debes emparejar con ${device.deviceName} antes de transferir archivos.';
      notifyListeners();
      return;
    }
    try {
      final itemsToSend = List<SelectedMediaItem>.from(_selectedMedia);
      final paths = itemsToSend.map((e) => e.path).toList();
      final transferId = await rust_api.startSendFiles(
        ip: device.ipAddress,
        port: device.port,
        peerDeviceId: device.deviceId,
        filePaths: paths,
      );
      _pendingSendPaths[transferId] = List<String>.from(paths);
      _allSendPaths[transferId] = List<String>.from(paths);
      for (final item in itemsToSend) {
        _itemProgressByPath[item.path] = ItemSendProgress(
          transferId: transferId,
          bytesTransferred: 0,
          totalBytes: item.sizeBytes,
          speedBytesPerSec: 0,
          queued: true,
        );
      }
      _activeTransfers[transferId] = ActiveTransfer(
        transferId: transferId,
        direction: 'send',
        fileName: 'Esperando aceptación de ${device.deviceName}...',
        bytesTransferred: 0,
        totalBytes: selectedTotalBytes,
        speedBytesPerSec: 0,
      );
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'Error al iniciar envío: $e';
      notifyListeners();
    }
  }

  Future<void> respondToOffer(bool accept) async {
    final offer = _pendingOffer;
    if (offer == null) return;
    _pendingOffer = null;
    if (accept) {
      _activeTransfers[offer.transferId] = ActiveTransfer(
        transferId: offer.transferId,
        direction: 'receive',
        fileName: offer.items.isNotEmpty ? offer.items.first.fileName : '',
        bytesTransferred: 0,
        totalBytes: offer.totalBytes,
        speedBytesPerSec: 0,
      );
    }
    notifyListeners();
    try {
      await rust_api.respondToOffer(
        transferId: offer.transferId,
        accept: accept,
      );
    } catch (e) {
      _activeTransfers.remove(offer.transferId);
      _bannerMessage = 'Error al responder a la transferencia: $e';
      notifyListeners();
    }
  }

  void _updatePerItemSendProgress({
    required String transferId,
    required String fileName,
    required int bytesTransferred,
    required int totalBytes,
    required int speedBytesPerSec,
  }) {
    final orderedPaths = _pendingSendPaths[transferId];
    if (orderedPaths == null || orderedPaths.isEmpty) return;

    final currentIdx = orderedPaths.indexWhere(
      (path) => p.basename(path) == fileName,
    );
    if (currentIdx == -1) return;

    // Any earlier items in this sequential batch have already completed & passed SHA-256 ack:
    // remove them from the selection list immediately.
    if (currentIdx > 0) {
      final completedPaths = orderedPaths.sublist(0, currentIdx);
      final completedSet = completedPaths.toSet();
      _selectedMedia.removeWhere((item) => completedSet.contains(item.path));
      for (final path in completedPaths) {
        _itemProgressByPath.remove(path);
      }
      orderedPaths.removeRange(0, currentIdx);
    }

    final currentPath = orderedPaths.first;
    _itemProgressByPath[currentPath] = ItemSendProgress(
      transferId: transferId,
      bytesTransferred: bytesTransferred,
      totalBytes: totalBytes,
      speedBytesPerSec: speedBytesPerSec,
      queued: false,
      verifying: totalBytes > 0 && bytesTransferred >= totalBytes,
    );
  }

  Future<void> cancelTransfer(String transferId) async {
    await rust_api.cancelTransfer(transferId: transferId);
    _activeTransfers.remove(transferId);
    _allSendPaths.remove(transferId);
    final cancelledPaths = _pendingSendPaths.remove(transferId);
    if (cancelledPaths != null) {
      for (final path in cancelledPaths) {
        _itemProgressByPath.remove(path);
      }
    }
    notifyListeners();
  }

  Future<void> updateDeviceName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    try {
      if (enableNativeBridge) {
        await rust_api.updateDeviceName(newName: trimmed);
        _status = await rust_api.getEngineStatus();
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefDeviceName, trimmed);
      _bannerMessage = 'Nombre actualizado a "$trimmed".';
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'No se pudo cambiar el nombre: $e';
      notifyListeners();
    }
  }

  static ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _themeModeToString(ThemeMode mode) => switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final value = _themeModeToString(mode);
    if (enableNativeBridge) {
      await FileOpenerService.setMacOsWindowAppearance(value);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefThemeMode, value);
  }

  Future<void> setLocaleCode(String code) async {
    if (code != 'system' && code != 'es' && code != 'en') return;
    _localeCode = code;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLocaleCode, code);
  }

  Future<void> setAutoAcceptTransfers(bool enabled) async {
    _autoAcceptTransfers = enabled;
    notifyListeners();
    try {
      if (enableNativeBridge) {
        await rust_api.setAutoAcceptTransfers(enabled: enabled);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoAccept, enabled);
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'No se pudo cambiar la configuración: $e';
      notifyListeners();
    }
  }

  Future<void> refreshStoragePermission() async {
    if (!Platform.isAndroid) return;
    _hasExternalStorageAccess =
        await AndroidStorageService.hasExternalStorageAccess();
    _androidPublicPaths = await AndroidStorageService.getPublicStoragePaths();
    _isAccessibilityEnabled =
        await AndroidMirrorService.isAccessibilityEnabled();
    notifyListeners();
  }

  Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    await AndroidMirrorService.openAccessibilitySettings();
  }

  void _setupMacOsMirrorWindowHandler() {
    _mirrorWindowChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'remoteAction':
          final args = call.arguments as Map<dynamic, dynamic>?;
          if (args == null) return;
          final map = args.map((k, v) => MapEntry(k.toString(), v));
          final sid = _activeMirrorSessionId;
          if (sid != null && enableNativeBridge) {
            rust_api.sendRemoteInput(
              sessionId: sid,
              actionJson: jsonEncode(map),
            );
          }
          break;
        case 'windowClosed':
          if (_isMirrorDetached) {
            _isMirrorDetached = false;
            notifyListeners();
          }
          break;
      }
    });
  }

  Future<void> detachMirrorWindow() async {
    if (!Platform.isMacOS || !isMirrorActive || _isMirrorDetached) return;
    _isMirrorDetached = true;
    notifyListeners();
    try {
      await _mirrorWindowChannel.invokeMethod<void>('openFloatingWindow', {
        'title': _activeMirrorDeviceName ?? 'Android',
        'width': _mirrorWidth,
        'height': _mirrorHeight,
      });
      final latest = mirrorFrameNotifier.value;
      if (latest != null) {
        await _mirrorWindowChannel.invokeMethod<void>(
          'updateFloatingFrame',
          {'bytes': latest},
        );
      }
    } catch (_) {
      _isMirrorDetached = false;
      notifyListeners();
    }
  }

  Future<void> attachMirrorWindow() async {
    if (!_isMirrorDetached) return;
    _isMirrorDetached = false;
    notifyListeners();
    if (Platform.isMacOS) {
      try {
        await _mirrorWindowChannel.invokeMethod<void>('closeFloatingWindow');
      } catch (_) {}
    }
  }

  Future<void> startMirrorSession(rust_api.DiscoveredDeviceDto device) async {
    if (!enableNativeBridge) return;
    await stopMirrorSession();
    final sessionId =
        'mirror-${DateTime.now().microsecondsSinceEpoch}-${device.deviceId.hashCode}';
    _activeMirrorSessionId = sessionId;
    _activeMirrorDeviceName = device.deviceName;
    _mirrorConnecting = true;
    mirrorFrameNotifier.value = null;
    notifyListeners();

    try {
      final stream = rust_api.startMirrorSession(
        ip: device.ipAddress,
        port: device.port,
        peerDeviceId: device.deviceId,
        sessionId: sessionId,
        maxWidth: 540,
        fps: 15,
        quality: 65,
      );
      _mirrorClientFrameSub?.cancel();
      _mirrorClientFrameSub = stream.listen(
        (packet) {
          if (packet.length < 2) return;
          final kind = packet[0];
          final payload = Uint8List.sublistView(packet, 1);
          if (kind == 0x01) {
            mirrorFrameNotifier.value = payload;
            if (_isMirrorDetached && Platform.isMacOS) {
              _mirrorWindowChannel.invokeMethod<void>(
                'updateFloatingFrame',
                {'bytes': payload},
              );
            }
          } else if (kind == 0x02 && _mirrorAudioEnabled && Platform.isMacOS) {
            _mirrorWindowChannel.invokeMethod<void>(
              'playAudioChunk',
              {'bytes': payload},
            );
          }
        },
        onError: (Object err) {
          _cleanupMirrorState();
          _bannerMessage = 'Error al conectar pantalla: $err';
          notifyListeners();
        },
        onDone: () {
          _cleanupMirrorState();
          notifyListeners();
        },
      );
    } catch (e) {
      _cleanupMirrorState();
      _bannerMessage = 'No se pudo iniciar la pantalla remota: $e';
      notifyListeners();
    }
  }

  Future<void> respondToMirrorRequest(bool accept) async {
    final prompt = _pendingMirror;
    if (prompt == null) return;
    _pendingMirror = null;
    notifyListeners();

    if (!accept) {
      try {
        await rust_api.respondToMirror(
          sessionId: prompt.sessionId,
          accept: false,
          width: 0,
          height: 0,
        );
      } catch (_) {}
      return;
    }

    final grant = await AndroidMirrorService.requestScreenCapture(
      maxWidth: prompt.maxWidth,
      fps: prompt.fps,
      quality: prompt.quality,
    );
    if (!grant.granted) {
      try {
        await rust_api.respondToMirror(
          sessionId: prompt.sessionId,
          accept: false,
          width: 0,
          height: 0,
        );
      } catch (_) {}
      return;
    }

    _activeMirrorSessionId = prompt.sessionId;
    _androidCaptureFrameSub?.cancel();
    _androidCaptureFrameSub = AndroidMirrorService.frameStream.listen(
      (jpeg) {
        final sid = _activeMirrorSessionId;
        if (sid != null) {
          rust_api.pushMirrorFrame(sessionId: sid, jpegBytes: jpeg);
        }
      },
      onDone: () {
        if (_activeMirrorSessionId != null) {
          stopMirrorSession();
        }
      },
    );
    _androidAudioSub?.cancel();
    _androidAudioSub = AndroidMirrorService.audioStream.listen(
      (pcm) {
        final sid = _activeMirrorSessionId;
        if (sid != null) {
          rust_api.pushMirrorAudio(sessionId: sid, pcmBytes: pcm);
        }
      },
      onError: (_) {},
    );

    try {
      await rust_api.respondToMirror(
        sessionId: prompt.sessionId,
        accept: true,
        width: grant.width,
        height: grant.height,
      );
    } catch (e) {
      _cleanupMirrorState();
      _bannerMessage = 'No se pudo iniciar la transmisión: $e';
      notifyListeners();
    }
  }

  Future<void> stopMirrorSession() async {
    final sid = _activeMirrorSessionId;
    _cleanupMirrorState();
    notifyListeners();
    if (sid != null && enableNativeBridge) {
      await rust_api.stopMirrorSession(sessionId: sid);
    }
  }

  void _cleanupMirrorState() {
    _mirrorClientFrameSub?.cancel();
    _mirrorClientFrameSub = null;
    _androidCaptureFrameSub?.cancel();
    _androidCaptureFrameSub = null;
    _androidAudioSub?.cancel();
    _androidAudioSub = null;
    if (Platform.isAndroid && _activeMirrorSessionId != null) {
      AndroidMirrorService.stopScreenCapture();
    }
    if (Platform.isMacOS && _isMirrorDetached) {
      _mirrorWindowChannel.invokeMethod<void>('closeFloatingWindow');
    }
    if (Platform.isMacOS && _mirrorAudioEnabled) {
      _mirrorWindowChannel.invokeMethod<void>('stopAudioPlayer');
    }
    _isMirrorDetached = false;
    _mirrorAudioEnabled = false;
    _mirrorScreenDimmed = false;
    _activeMirrorSessionId = null;
    _activeMirrorDeviceName = null;
    _mirrorConnecting = false;
    mirrorFrameNotifier.value = null;
  }

  Future<void> setMirrorAudioEnabled(bool enabled) async {
    final sid = _activeMirrorSessionId;
    if (sid == null || !enableNativeBridge) return;
    _mirrorAudioEnabled = enabled;
    notifyListeners();
    if (Platform.isMacOS) {
      try {
        await _mirrorWindowChannel.invokeMethod<void>(
          enabled ? 'startAudioPlayer' : 'stopAudioPlayer',
        );
      } catch (_) {}
    }
    rust_api.sendRemoteInput(
      sessionId: sid,
      actionJson: jsonEncode({
        'action': 'set_audio_enabled',
        'enabled': enabled,
      }),
    );
  }

  void setMirrorScreenDim(bool enabled) {
    final sid = _activeMirrorSessionId;
    if (sid == null || !enableNativeBridge) return;
    _mirrorScreenDimmed = enabled;
    notifyListeners();
    rust_api.sendRemoteInput(
      sessionId: sid,
      actionJson: jsonEncode({
        'action': 'set_screen_dim',
        'enabled': enabled,
      }),
    );
  }

  Future<void> refreshAdbDevices() async {
    if (!Platform.isMacOS) return;
    _adbLoading = true;
    notifyListeners();
    try {
      _adbEnv = await _adbScrcpy.checkEnvironment();
      _adbDevices = await _adbScrcpy.listDevices();
    } finally {
      _adbLoading = false;
      notifyListeners();
    }
  }

  void setAdbTurnScreenOff(bool enabled) {
    _adbTurnScreenOff = enabled;
    notifyListeners();
  }

  void setAdbAudioEnabled(bool enabled) {
    _adbAudioEnabled = enabled;
    notifyListeners();
  }

  void setAdbAlwaysOnTop(bool enabled) {
    _adbAlwaysOnTop = enabled;
    notifyListeners();
  }

  Future<bool> enableAdbWifiFromUsb(String usbSerial) async {
    if (!Platform.isMacOS) return false;
    _adbLoading = true;
    notifyListeners();
    final res = await _adbScrcpy.enableWifiFromUsb(usbSerial);
    _bannerMessage = res.ok
        ? 'ADB Wi-Fi activado en ${res.endpoint}. Ya puedes desconectar el cable USB.'
        : 'No se pudo activar ADB Wi-Fi: ${res.message}';
    _adbDevices = await _adbScrcpy.listDevices();
    _adbLoading = false;
    notifyListeners();
    return res.ok;
  }

  Future<bool> connectAdbWifi(String hostPort) async {
    if (!Platform.isMacOS) return false;
    _adbLoading = true;
    notifyListeners();
    final res = await _adbScrcpy.connectWifi(hostPort);
    _bannerMessage = res.ok
        ? 'Conectado por ADB Wi-Fi a ${res.endpoint}.'
        : 'No se pudo conectar por ADB Wi-Fi: ${res.message}';
    _adbDevices = await _adbScrcpy.listDevices();
    _adbLoading = false;
    notifyListeners();
    return res.ok;
  }

  AdbQrPairingSession createAdbQrSession() =>
      _adbScrcpy.createQrPairingSession();

  Future<String?> discoverAdbMdnsConnectEndpoint() =>
      _adbScrcpy.findBestMdnsConnectEndpoint();

  /// Checks if Android has scanned the QR code and advertised the matching
  /// `_adb-tls-pairing._tcp` service. When found, pairs and auto-connects.
  /// Returns `null` if not scanned yet, or an [AdbActionResult] once attempted.
  Future<AdbActionResult?> pollAdbQrPairing(
    AdbQrPairingSession session, {
    void Function(String stage)? onStage,
  }) async {
    if (!Platform.isMacOS) return null;
    final services = await _adbScrcpy.listMdnsServices();
    AdbMdnsService? pairingMatch;
    for (final svc in services) {
      if (svc.serviceType == '_adb-tls-pairing._tcp' &&
          svc.instanceName == session.serviceName) {
        pairingMatch = svc;
        break;
      }
    }
    if (pairingMatch == null) return null;

    onStage?.call('pairing');
    final pairRes =
        await _adbScrcpy.pairWifi(pairingMatch.endpoint, session.password);
    if (!pairRes.ok) {
      _bannerMessage = 'Error al emparejar por QR: ${pairRes.message}';
      notifyListeners();
      return pairRes;
    }

    onStage?.call('connecting');
    // Modern ADB auto-connects the paired phone via mDNS (_adb-tls-connect._tcp).
    // Check for that first so we don't create a duplicate IP:port connection.
    for (int attempt = 0; attempt < 5; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final current = await _adbScrcpy.listDevices();
      final autoConnected = current.any(
        (d) => d.isReady && d.serial.contains('_adb-tls-connect'),
      );
      if (autoConnected) {
        _adbDevices = current;
        _bannerMessage = 'Conectado por QR correctamente.';
        notifyListeners();
        return pairRes;
      }
    }

    // Fallback: if ADB didn't auto-connect via mDNS, connect explicitly by IP:port.
    final targetIp = pairingMatch.ip;
    final updated = await _adbScrcpy.listMdnsServices();
    String? connectEndpoint;
    for (final svc in updated) {
      if (svc.serviceType == '_adb-tls-connect._tcp' && svc.ip == targetIp) {
        connectEndpoint = svc.endpoint;
        break;
      }
    }

    if (connectEndpoint != null) {
      final connRes = await _adbScrcpy.connectWifi(connectEndpoint);
      _adbDevices = await _adbScrcpy.listDevices();
      _bannerMessage = connRes.ok
          ? 'Conectado por QR a $connectEndpoint.'
          : 'Emparejado por QR. Conecta manualmente a $connectEndpoint.';
      notifyListeners();
      return connRes;
    }

    _adbDevices = await _adbScrcpy.listDevices();
    _bannerMessage =
        'Emparejado por QR correctamente. Ahora pulsa Conectar con la IP y puerto del teléfono.';
    notifyListeners();
    return pairRes;
  }

  Future<bool> pairAdbWifi(String hostPort, String code) async {
    if (!Platform.isMacOS) return false;
    _adbLoading = true;
    notifyListeners();
    final res = await _adbScrcpy.pairWifi(hostPort, code);
    _bannerMessage = res.ok
        ? 'Emparejado con Depuración inalámbrica. Ahora conéctate con el puerto de conexión.'
        : 'No se pudo emparejar ADB Wi-Fi: ${res.message}';
    _adbDevices = await _adbScrcpy.listDevices();
    _adbLoading = false;
    notifyListeners();
    return res.ok;
  }

  Future<void> disconnectAdbWifi(String endpoint) async {
    if (!Platform.isMacOS) return;
    if (_adbScrcpy.activeSerial == endpoint) {
      await stopAdbMirror();
    }
    await _adbScrcpy.disconnectWifi(endpoint);
    await refreshAdbDevices();
  }

  Future<void> startAdbMirror(AdbDevice device) async {
    if (!Platform.isMacOS) return;
    // Stop LAN mirror if active so both don't fight over the phone display.
    if (_activeMirrorSessionId != null) {
      await stopMirrorSession();
    }
    _activeAdbDevice = device;
    final res = await _adbScrcpy.startScrcpy(
      serial: device.serial,
      windowTitle: 'SHAR-ING · ${device.displayName}',
      turnScreenOff: _adbTurnScreenOff,
      enableAudio: _adbAudioEnabled,
      alwaysOnTop: _adbAlwaysOnTop,
      onExit: (err) {
        if (!_adbScrcpy.isRunning) {
          _activeAdbDevice = null;
        }
        if (err != null && err.isNotEmpty) {
          _bannerMessage = 'Pantalla ADB finalizada: $err';
        }
        notifyListeners();
      },
    );
    if (!res.ok) {
      _activeAdbDevice = null;
      _bannerMessage = res.message;
    }
    notifyListeners();
  }

  Future<void> toggleAdbPhysicalScreenPower() async {
    final device = _activeAdbDevice;
    if (!Platform.isMacOS || device == null || !isAdbMirrorActive) return;
    final nextTurnOff = !_adbTurnScreenOff;
    _adbTurnScreenOff = nextTurnOff;
    notifyListeners();

    await _adbScrcpy.stopScrcpy();
    if (!nextTurnOff) {
      await _adbScrcpy.wakePhysicalScreen(device.serial);
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await startAdbMirror(device);
  }

  Future<void> stopAdbMirror() async {
    final serial = _adbScrcpy.activeSerial;
    final wasOff = _adbTurnScreenOff;
    _activeAdbDevice = null;
    await _adbScrcpy.stopScrcpy();
    if (serial != null && wasOff) {
      await _adbScrcpy.wakePhysicalScreen(serial);
    }
    notifyListeners();
  }

  void sendRemoteTap(double xNorm, double yNorm) {
    final sid = _activeMirrorSessionId;
    if (sid == null || !enableNativeBridge) return;
    rust_api.sendRemoteInput(
      sessionId: sid,
      actionJson: jsonEncode({
        'action': 'tap',
        'x_norm': xNorm,
        'y_norm': yNorm,
      }),
    );
  }

  void sendRemoteSwipe(
    double startX,
    double startY,
    double endX,
    double endY,
    int durationMs,
  ) {
    final sid = _activeMirrorSessionId;
    if (sid == null || !enableNativeBridge) return;
    rust_api.sendRemoteInput(
      sessionId: sid,
      actionJson: jsonEncode({
        'action': 'swipe',
        'start_x': startX,
        'start_y': startY,
        'end_x': endX,
        'end_y': endY,
        'duration_ms': durationMs,
      }),
    );
  }

  void sendRemoteGlobalAction(String kind) {
    final sid = _activeMirrorSessionId;
    if (sid == null || !enableNativeBridge) return;
    rust_api.sendRemoteInput(
      sessionId: sid,
      actionJson: jsonEncode({
        'action': 'global_action',
        'kind': kind,
      }),
    );
  }

  Future<void> requestExternalStorageAccess() async {
    if (!Platform.isAndroid) return;
    await AndroidStorageService.requestExternalStorageAccess();
  }

  Future<void> setDownloadDirectory(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;

    if (Platform.isAndroid && trimmed.startsWith('/storage/')) {
      final hasAccess = await AndroidStorageService.hasExternalStorageAccess();
      _hasExternalStorageAccess = hasAccess;
      if (!hasAccess) {
        _bannerMessage =
            'Concede el permiso de almacenamiento externo para guardar en $trimmed.';
        notifyListeners();
        await AndroidStorageService.requestExternalStorageAccess();
        return;
      }
    }

    try {
      if (enableNativeBridge) {
        await rust_api.updateDownloadDir(path: trimmed);
        _status = await rust_api.getEngineStatus();
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefDownloadDir, trimmed);
      _bannerMessage = 'Carpeta de destino actualizada a $trimmed.';
      notifyListeners();
    } catch (e) {
      _bannerMessage = 'No se pudo cambiar la carpeta de destino: $e';
      notifyListeners();
    }
  }

  Future<void> chooseDownloadDirectory() async {
    if (Platform.isAndroid) {
      final hasAccess = await AndroidStorageService.hasExternalStorageAccess();
      _hasExternalStorageAccess = hasAccess;
      if (!hasAccess) {
        _bannerMessage =
            'Primero activa el acceso a almacenamiento externo en Ajustes del sistema.';
        notifyListeners();
        await AndroidStorageService.requestExternalStorageAccess();
        return;
      }
    }
    final chosen = await _mediaPicker.pickDestinationDirectory(
      initialDirectory: _status?.downloadDir,
    );
    if (chosen == null || chosen.isEmpty) return;
    await setDownloadDirectory(chosen);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _eventSub?.cancel();
    _cleanupMirrorState();
    _adbScrcpy.stopScrcpy();
    mirrorFrameNotifier.dispose();
    if (enableNativeBridge) {
      rust_api.stopEngine();
      _historyDb.close();
    }
    super.dispose();
  }
}
