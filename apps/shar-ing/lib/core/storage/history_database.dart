import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../bridge/engine_models.dart';

/// Local SQLite database storing SHAR-ING transfer history on Android and macOS.
class HistoryDatabase {
  static const String _dbFileName = 'sharing_history.db';
  static const String _tableName = 'transfer_history';
  static const int _dbVersion = 2;

  Database? _db;

  Future<Database> _open() async {
    if (_db != null && _db!.isOpen) return _db!;

    final supportDir = await getApplicationSupportDirectory();
    final dbPath = p.join(supportDir.path, _dbFileName);

    _db = await openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            transfer_id TEXT NOT NULL,
            direction TEXT NOT NULL,
            peer_device_name TEXT NOT NULL,
            file_count INTEGER NOT NULL,
            total_bytes INTEGER NOT NULL,
            verified INTEGER NOT NULL,
            succeeded INTEGER NOT NULL,
            timestamp_ms INTEGER NOT NULL,
            error_message TEXT,
            base_dir TEXT,
            relative_paths_json TEXT NOT NULL DEFAULT '[]',
            saved_paths_json TEXT NOT NULL DEFAULT '[]'
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_transfer_history_ts ON $_tableName(timestamp_ms DESC)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE $_tableName ADD COLUMN base_dir TEXT');
          await db.execute(
            "ALTER TABLE $_tableName ADD COLUMN relative_paths_json TEXT NOT NULL DEFAULT '[]'",
          );
        }
      },
    );
    return _db!;
  }

  Future<int> insert(TransferHistoryEntry entry) async {
    final db = await _open();
    return db.insert(_tableName, _toRow(entry));
  }

  Future<void> updatePaths({
    required int id,
    required String? baseDir,
    required List<String> relativePaths,
    required List<String> savedPaths,
  }) async {
    final db = await _open();
    await db.update(
      _tableName,
      {
        'base_dir': baseDir,
        'relative_paths_json': jsonEncode(relativePaths),
        'saved_paths_json': jsonEncode(savedPaths),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<TransferHistoryEntry>> list({
    int limit = 200,
    String? directionFilter,
  }) async {
    final db = await _open();
    final rows = await db.query(
      _tableName,
      where: directionFilter != null ? 'direction = ?' : null,
      whereArgs: directionFilter != null ? [directionFilter] : null,
      orderBy: 'timestamp_ms DESC, id DESC',
      limit: limit,
    );
    return rows.map(_fromRow).toList();
  }

  Future<void> deleteById(int id) async {
    final db = await _open();
    await db.delete(_tableName, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearAll() async {
    final db = await _open();
    await db.delete(_tableName);
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Map<String, Object?> _toRow(TransferHistoryEntry e) => {
    'transfer_id': e.transferId,
    'direction': e.direction,
    'peer_device_name': e.peerDeviceName,
    'file_count': e.fileCount,
    'total_bytes': e.totalBytes,
    'verified': e.verified ? 1 : 0,
    'succeeded': e.succeeded ? 1 : 0,
    'timestamp_ms': e.timestampMs,
    'error_message': e.errorMessage,
    'base_dir': e.baseDir,
    'relative_paths_json': jsonEncode(e.relativePaths),
    'saved_paths_json': jsonEncode(e.savedPaths),
  };

  TransferHistoryEntry _fromRow(Map<String, Object?> row) {
    List<String> decodeStringList(Object? raw) {
      final s = raw as String? ?? '[]';
      try {
        return (jsonDecode(s) as List<dynamic>)
            .map((e) => e.toString())
            .toList();
      } catch (_) {
        return const [];
      }
    }

    return TransferHistoryEntry(
      id: (row['id'] as num?)?.toInt(),
      transferId: row['transfer_id'] as String? ?? '',
      direction: row['direction'] as String? ?? 'send',
      peerDeviceName: row['peer_device_name'] as String? ?? 'Dispositivo',
      fileCount: (row['file_count'] as num?)?.toInt() ?? 0,
      totalBytes: (row['total_bytes'] as num?)?.toInt() ?? 0,
      verified: ((row['verified'] as num?)?.toInt() ?? 0) == 1,
      succeeded: ((row['succeeded'] as num?)?.toInt() ?? 0) == 1,
      timestampMs: (row['timestamp_ms'] as num?)?.toInt() ?? 0,
      errorMessage: row['error_message'] as String?,
      baseDir: row['base_dir'] as String?,
      relativePaths: decodeStringList(row['relative_paths_json']),
      savedPaths: decodeStringList(row['saved_paths_json']),
    );
  }
}
