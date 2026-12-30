import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class AdbDevice {
  const AdbDevice({
    required this.serial,
    required this.state,
    required this.model,
    required this.isWifi,
  });

  final String serial;
  final String state;
  final String model;
  final bool isWifi;

  bool get isReady => state == 'device';
  String get displayName {
    final cleanModel = model.replaceAll('_', ' ').trim();
    if (cleanModel.isNotEmpty) {
      if (serial.contains('_adb-tls-connect')) {
        return cleanModel;
      }
      return '$cleanModel ($serial)';
    }
    return serial;
  }
}

class AdbScrcpyEnvironment {
  const AdbScrcpyEnvironment({
    required this.adbPath,
    required this.scrcpyPath,
  });

  final String? adbPath;
  final String? scrcpyPath;

  bool get hasAdb => adbPath != null;
  bool get hasScrcpy => scrcpyPath != null;
  bool get isReady => hasAdb && hasScrcpy;
}

class AdbActionResult {
  const AdbActionResult({
    required this.ok,
    required this.message,
    this.endpoint,
  });

  final bool ok;
  final String message;
  final String? endpoint;
}

class AdbMdnsService {
  const AdbMdnsService({
    required this.instanceName,
    required this.serviceType,
    required this.endpoint,
  });

  final String instanceName;
  final String serviceType;
  final String endpoint;

  String get ip => endpoint.split(':').first;
}

class AdbQrPairingSession {
  const AdbQrPairingSession({
    required this.serviceName,
    required this.password,
  });

  final String serviceName;
  final String password;

  /// Official Android Wireless Debugging QR payload format.
  String get qrPayload => 'WIFI:T:ADB;S:$serviceName;P:$password;;';
}

/// Manages ADB (USB & Wi-Fi) discovery and scrcpy screen mirroring on macOS.
/// Enables true 100% hardware screen-off (--turn-screen-off), 60 FPS video,
/// lock-screen interaction, and audio redirection (muting the phone speaker).
class AdbScrcpyService {
  Process? _scrcpyProcess;
  String? _activeSerial;

  bool get isRunning => _scrcpyProcess != null;
  String? get activeSerial => _activeSerial;

  Future<AdbScrcpyEnvironment> checkEnvironment() async {
    if (!Platform.isMacOS) {
      return const AdbScrcpyEnvironment(adbPath: null, scrcpyPath: null);
    }
    final adb = await _findBinary(
      'adb',
      extraCandidates: [
        '${Platform.environment['HOME'] ?? ''}/Library/Android/sdk/platform-tools/adb',
        '/opt/homebrew/bin/adb',
        '/usr/local/bin/adb',
      ],
    );
    final scrcpy = await _findBinary(
      'scrcpy',
      extraCandidates: [
        '/opt/homebrew/bin/scrcpy',
        '/usr/local/bin/scrcpy',
      ],
    );
    return AdbScrcpyEnvironment(adbPath: adb, scrcpyPath: scrcpy);
  }

  Future<String?> _findBinary(
    String name, {
    required List<String> extraCandidates,
  }) async {
    for (final candidate in extraCandidates) {
      if (candidate.isEmpty) continue;
      if (await File(candidate).exists()) {
        return candidate;
      }
    }
    try {
      final res = await Process.run('which', [name]);
      if (res.exitCode == 0) {
        final found = (res.stdout as String).trim();
        if (found.isNotEmpty && await File(found).exists()) {
          return found;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<AdbDevice>> listDevices() async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) return const [];

    try {
      final res = await Process.run(adb, ['devices', '-l']);
      if (res.exitCode != 0) return const [];
      final lines = const LineSplitter().convert(res.stdout as String);
      final rawDevices = <AdbDevice>[];
      for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty ||
            line.startsWith('List of devices') ||
            line.startsWith('*')) {
          continue;
        }
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length < 2) continue;
        final serial = parts[0];
        final state = parts[1];
        String model = '';
        for (final token in parts.skip(2)) {
          if (token.startsWith('model:')) {
            model = token.substring('model:'.length);
            break;
          }
        }
        final isWifi =
            serial.contains(':') || serial.contains('_adb-tls-connect');
        rawDevices.add(
          AdbDevice(
            serial: serial,
            state: state,
            model: model,
            isWifi: isWifi,
          ),
        );
      }

      // Deduplicate Wi-Fi entries when ADB has both an mDNS TLS entry
      // (`adb-..._adb-tls-connect._tcp`) and a direct `ip:port` entry for the same phone.
      final mdnsServices = await listMdnsServices();
      final tlsEndpoints = mdnsServices
          .where((s) => s.serviceType == '_adb-tls-connect._tcp')
          .map((s) => s.endpoint)
          .toSet();
      final hasTlsSerial = rawDevices
          .any((d) => d.isReady && d.serial.contains('_adb-tls-connect'));

      final deduped = <AdbDevice>[];
      for (final dev in rawDevices) {
        if (hasTlsSerial &&
            dev.isWifi &&
            !dev.serial.contains('_adb-tls-connect') &&
            tlsEndpoints.contains(dev.serial)) {
          // Prefer the native mDNS TLS connection over the duplicate IP:port alias.
          continue;
        }
        deduped.add(dev);
      }
      return deduped;
    } catch (_) {
      return const [];
    }
  }

  AdbQrPairingSession createQrPairingSession() {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    String randomToken(int len) =>
        List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();
    return AdbQrPairingSession(
      serviceName: 'studio-${randomToken(10)}',
      password: randomToken(10),
    );
  }

  Future<List<AdbMdnsService>> listMdnsServices() async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) return const [];
    try {
      final res = await Process.run(adb, ['mdns', 'services']);
      if (res.exitCode != 0) return const [];
      final lines = const LineSplitter().convert(res.stdout as String);
      final services = <AdbMdnsService>[];
      for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty ||
            line.startsWith('List of') ||
            line.startsWith('*')) {
          continue;
        }
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length < 3) continue;
        services.add(
          AdbMdnsService(
            instanceName: parts[0],
            serviceType: parts[1],
            endpoint: parts[2],
          ),
        );
      }
      return services;
    } catch (_) {
      return const [];
    }
  }

  Future<String?> findBestMdnsConnectEndpoint() async {
    final services = await listMdnsServices();
    for (final s in services) {
      if (s.serviceType == '_adb-tls-connect._tcp') {
        return s.endpoint;
      }
    }
    for (final s in services) {
      if (s.serviceType == '_adb._tcp') {
        return s.endpoint;
      }
    }
    return null;
  }

  Future<AdbActionResult> connectWifi(String rawHostPort) async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) {
      return const AdbActionResult(
        ok: false,
        message: 'ADB no encontrado en el Mac.',
      );
    }
    var endpoint = rawHostPort.trim();
    if (endpoint.isEmpty) {
      return const AdbActionResult(
        ok: false,
        message: 'Ingresa una dirección IP y puerto (ej. 192.168.15.11:5555).',
      );
    }
    if (!endpoint.contains(':')) {
      endpoint = '$endpoint:5555';
    }
    try {
      final res = await Process.run(adb, ['connect', endpoint]);
      final out = '${res.stdout}\n${res.stderr}'.trim();
      final ok = res.exitCode == 0 &&
          (out.toLowerCase().contains('connected to') ||
              out.toLowerCase().contains('already connected'));
      return AdbActionResult(ok: ok, message: out, endpoint: endpoint);
    } catch (e) {
      return AdbActionResult(ok: false, message: e.toString());
    }
  }

  Future<AdbActionResult> pairWifi(String rawHostPort, String code) async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) {
      return const AdbActionResult(
        ok: false,
        message: 'ADB no encontrado en el Mac.',
      );
    }
    final endpoint = rawHostPort.trim();
    final trimmedCode = code.trim();
    if (endpoint.isEmpty || trimmedCode.isEmpty) {
      return const AdbActionResult(
        ok: false,
        message: 'Ingresa IP:puerto y el código de emparejamiento de 6 dígitos.',
      );
    }
    try {
      final res = await Process.run(adb, ['pair', endpoint, trimmedCode]);
      final out = '${res.stdout}\n${res.stderr}'.trim();
      final ok = res.exitCode == 0 &&
          out.toLowerCase().contains('successfully paired');
      return AdbActionResult(ok: ok, message: out, endpoint: endpoint);
    } catch (e) {
      return AdbActionResult(ok: false, message: e.toString());
    }
  }

  Future<AdbActionResult> enableWifiFromUsb(String usbSerial) async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) {
      return const AdbActionResult(
        ok: false,
        message: 'ADB no encontrado en el Mac.',
      );
    }
    try {
      final ipRes = await Process.run(
        adb,
        ['-s', usbSerial, 'shell', 'ip', '-f', 'inet', 'addr', 'show', 'wlan0'],
      );
      final ipOut = ipRes.stdout as String;
      final match = RegExp(r'inet\s+(\d+\.\d+\.\d+\.\d+)/').firstMatch(ipOut);
      final phoneIp = match?.group(1);
      if (phoneIp == null) {
        return const AdbActionResult(
          ok: false,
          message: 'No se pudo detectar la IP Wi-Fi del teléfono.',
        );
      }

      final tcpipRes = await Process.run(adb, ['-s', usbSerial, 'tcpip', '5555']);
      if (tcpipRes.exitCode != 0) {
        return AdbActionResult(
          ok: false,
          message: '${tcpipRes.stdout}\n${tcpipRes.stderr}'.trim(),
        );
      }

      await Future<void>.delayed(const Duration(milliseconds: 900));
      return await connectWifi('$phoneIp:5555');
    } catch (e) {
      return AdbActionResult(ok: false, message: e.toString());
    }
  }

  Future<AdbActionResult> disconnectWifi(String endpoint) async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) {
      return const AdbActionResult(ok: false, message: 'ADB no encontrado.');
    }
    try {
      final res = await Process.run(adb, ['disconnect', endpoint]);
      final out = '${res.stdout}\n${res.stderr}'.trim();
      return AdbActionResult(ok: res.exitCode == 0, message: out);
    } catch (e) {
      return AdbActionResult(ok: false, message: e.toString());
    }
  }

  Future<AdbActionResult> startScrcpy({
    required String serial,
    required String windowTitle,
    required bool turnScreenOff,
    required bool enableAudio,
    required bool alwaysOnTop,
    required void Function(String? errorMessage) onExit,
  }) async {
    await stopScrcpy();

    final env = await checkEnvironment();
    if (env.adbPath == null || env.scrcpyPath == null) {
      return const AdbActionResult(
        ok: false,
        message: 'Instala scrcpy (brew install scrcpy) y ADB para usar este modo.',
      );
    }

    final args = <String>[
      '--serial',
      serial,
      '--window-title',
      windowTitle,
      '--max-fps',
      '60',
      '--stay-awake',
      if (turnScreenOff) '--turn-screen-off',
      if (alwaysOnTop) '--always-on-top',
      if (!enableAudio) '--no-audio',
    ];

    try {
      final procEnv = Map<String, String>.from(Platform.environment);
      procEnv['ADB'] = env.adbPath!;
      final proc = await Process.start(
        env.scrcpyPath!,
        args,
        environment: procEnv,
      );
      _scrcpyProcess = proc;
      _activeSerial = serial;

      final errBuffer = StringBuffer();
      proc.stderr.transform(utf8.decoder).listen((chunk) {
        if (errBuffer.length < 1024) {
          errBuffer.write(chunk);
        }
      });
      proc.stdout.drain<void>();

      unawaited(
        proc.exitCode.then((code) {
          if (_scrcpyProcess == proc) {
            _scrcpyProcess = null;
            _activeSerial = null;
          }
          final err = code != 0 ? errBuffer.toString().trim() : null;
          onExit(err != null && err.isNotEmpty ? err : null);
        }),
      );

      return const AdbActionResult(ok: true, message: 'OK');
    } catch (e) {
      _scrcpyProcess = null;
      _activeSerial = null;
      return AdbActionResult(ok: false, message: e.toString());
    }
  }

  Future<void> wakePhysicalScreen(String serial) async {
    final env = await checkEnvironment();
    final adb = env.adbPath;
    if (adb == null) return;
    try {
      await Process.run(
        adb,
        ['-s', serial, 'shell', 'input', 'keyevent', 'KEYCODE_WAKEUP'],
      );
    } catch (_) {}
  }

  Future<void> stopScrcpy() async {
    final proc = _scrcpyProcess;
    _scrcpyProcess = null;
    _activeSerial = null;
    if (proc != null) {
      try {
        proc.kill(ProcessSignal.sigterm);
      } catch (_) {}
    }
  }
}
