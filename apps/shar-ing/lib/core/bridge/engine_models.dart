import 'dart:convert';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double value = bytes / 1024.0;
  int unitIndex = 0;
  while (value >= 1024.0 && unitIndex < units.length - 1) {
    value /= 1024.0;
    unitIndex++;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unitIndex]}';
}

String formatSpeed(int bytesPerSec) {
  if (bytesPerSec <= 0) return '0 B/s';
  return '${formatBytes(bytesPerSec)}/s';
}

String shortFingerprint(String fp) {
  if (fp.length <= 16) return fp;
  return '${fp.substring(0, 8)}:${fp.substring(8, 16)}';
}

class PendingPairingPrompt {
  const PendingPairingPrompt({
    required this.sessionId,
    required this.peerDeviceId,
    required this.peerDeviceName,
    required this.verificationCode,
    required this.isIncoming,
  });

  final String sessionId;
  final String peerDeviceId;
  final String peerDeviceName;
  final String verificationCode;
  final bool isIncoming;
}

class IncomingOfferItemInfo {
  const IncomingOfferItemInfo({
    required this.itemId,
    required this.fileName,
    required this.sizeBytes,
    required this.mediaKind,
  });

  final String itemId;
  final String fileName;
  final int sizeBytes;
  final String mediaKind;

  factory IncomingOfferItemInfo.fromJson(Map<String, dynamic> json) {
    return IncomingOfferItemInfo(
      itemId: json['item_id'] as String? ?? '',
      fileName: json['file_name'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      mediaKind: json['media_kind'] as String? ?? 'photo',
    );
  }
}

class PendingOfferPrompt {
  const PendingOfferPrompt({
    required this.transferId,
    required this.senderDeviceId,
    required this.senderDeviceName,
    required this.items,
    required this.totalBytes,
  });

  final String transferId;
  final String senderDeviceId;
  final String senderDeviceName;
  final List<IncomingOfferItemInfo> items;
  final int totalBytes;
}

class PendingMirrorPrompt {
  const PendingMirrorPrompt({
    required this.sessionId,
    required this.requesterDeviceId,
    required this.requesterDeviceName,
    required this.maxWidth,
    required this.fps,
    required this.quality,
  });

  final String sessionId;
  final String requesterDeviceId;
  final String requesterDeviceName;
  final int maxWidth;
  final int fps;
  final int quality;
}

class ActiveTransfer {
  const ActiveTransfer({
    required this.transferId,
    required this.direction,
    required this.fileName,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.speedBytesPerSec,
  });

  final String transferId;
  final String direction; // 'send' or 'receive'
  final String fileName;
  final int bytesTransferred;
  final int totalBytes;
  final int speedBytesPerSec;

  double get progress =>
      totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;
}

class ItemSendProgress {
  const ItemSendProgress({
    required this.transferId,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.speedBytesPerSec,
    this.queued = false,
    this.verifying = false,
  });

  final String transferId;
  final int bytesTransferred;
  final int totalBytes;
  final int speedBytesPerSec;
  final bool queued;
  final bool verifying;

  double get progress =>
      totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;
}

class TransferHistoryEntry {
  const TransferHistoryEntry({
    this.id,
    required this.transferId,
    required this.direction,
    required this.peerDeviceName,
    required this.fileCount,
    required this.totalBytes,
    required this.verified,
    required this.succeeded,
    required this.timestampMs,
    this.errorMessage,
    this.baseDir,
    this.relativePaths = const [],
    this.savedPaths = const [],
  });

  final int? id;
  final String transferId;
  final String direction;
  final String peerDeviceName;
  final int fileCount;
  final int totalBytes;
  final bool verified;
  final bool succeeded;
  final int timestampMs;
  final String? errorMessage;
  final String? baseDir;
  final List<String> relativePaths;
  final List<String> savedPaths;

  TransferHistoryEntry copyWith({
    int? id,
    String? baseDir,
    List<String>? relativePaths,
    List<String>? savedPaths,
  }) {
    return TransferHistoryEntry(
      id: id ?? this.id,
      transferId: transferId,
      direction: direction,
      peerDeviceName: peerDeviceName,
      fileCount: fileCount,
      totalBytes: totalBytes,
      verified: verified,
      succeeded: succeeded,
      timestampMs: timestampMs,
      errorMessage: errorMessage,
      baseDir: baseDir ?? this.baseDir,
      relativePaths: relativePaths ?? this.relativePaths,
      savedPaths: savedPaths ?? this.savedPaths,
    );
  }

  Map<String, dynamic> toJson() => {
    'transferId': transferId,
    'direction': direction,
    'peerDeviceName': peerDeviceName,
    'fileCount': fileCount,
    'totalBytes': totalBytes,
    'verified': verified,
    'succeeded': succeeded,
    'timestampMs': timestampMs,
    'errorMessage': errorMessage,
    'baseDir': baseDir,
    'relativePaths': relativePaths,
    'savedPaths': savedPaths,
  };

  factory TransferHistoryEntry.fromJson(Map<String, dynamic> json) {
    return TransferHistoryEntry(
      transferId: json['transferId'] as String? ?? '',
      direction: json['direction'] as String? ?? 'send',
      peerDeviceName: json['peerDeviceName'] as String? ?? 'Dispositivo',
      fileCount: (json['fileCount'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      verified: json['verified'] as bool? ?? false,
      succeeded: json['succeeded'] as bool? ?? false,
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      errorMessage: json['errorMessage'] as String?,
      baseDir: json['baseDir'] as String?,
      relativePaths: (json['relativePaths'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      savedPaths: (json['savedPaths'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  static String encodeList(List<TransferHistoryEntry> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<TransferHistoryEntry> decodeList(String raw) {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => TransferHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
