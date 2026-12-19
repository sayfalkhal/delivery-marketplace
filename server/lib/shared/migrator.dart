import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:postgres/postgres.dart';

final _log = Logger('migrator');

/// One migration file: `NNNN_name.sql` (e.g. `0001_baseline.sql`).
class MigrationFile {
  MigrationFile(this.version, this.name, this.sql, this.checksum);

  final String version;
  final String name;
  final String sql;
  final String checksum;

  static final _fileName = RegExp(r'^(\d{4})_([a-z0-9_]+)\.sql$');

  /// Parses [fileName]; returns null if it is not a migration file name.
  static MigrationFile? parse(String fileName, String sql) {
    final m = _fileName.firstMatch(fileName);
    if (m == null) return null;
    return MigrationFile(m.group(1)!, m.group(2)!, sql, checksumOf(sql));
  }
}

/// Stable checksum (FNV-1a 64-bit, hex) used to detect edits to applied files.
String checksumOf(String sql) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final b in utf8.encode(sql)) {
    hash ^= b;
    hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

class MigrationException implements Exception {
  MigrationException(this.message);
  final String message;
  @override
  String toString() => 'MigrationException: $message';
}

/// Loads and orders migration files from [dir]. Throws on duplicate versions.
List<MigrationFile> loadMigrations(Directory dir) {
  final files = <MigrationFile>[];
  for (final entity in dir.listSync().whereType<File>()) {
    final name = entity.uri.pathSegments.last;
    final parsed = MigrationFile.parse(name, entity.readAsStringSync());
    if (parsed != null) files.add(parsed);
  }
  files.sort((a, b) => a.version.compareTo(b.version));
  for (var i = 1; i < files.length; i++) {
    if (files[i].version == files[i - 1].version) {
      throw MigrationException('Duplicate migration version ${files[i].version}');
    }
  }
  return files;
}

/// Returns migrations that still need to run, after validating that every
/// already-applied migration still exists and has an unchanged checksum.
/// [applied] maps version -> checksum.
List<MigrationFile> pendingMigrations(
  List<MigrationFile> all,
  Map<String, String> applied,
) {
  final byVersion = {for (final m in all) m.version: m};
  for (final entry in applied.entries) {
    final file = byVersion[entry.key];
    if (file == null) {
      throw MigrationException(
          'Applied migration ${entry.key} is missing from the migrations directory');
    }
    if (file.checksum != entry.value) {
      throw MigrationException(
          'Migration ${entry.key}_${file.name} was modified after being applied');
    }
  }
  return all.where((m) => !applied.containsKey(m.version)).toList();
}

const _lockId = 727274; // arbitrary constant: serialises concurrent migrators

/// Applies all pending migrations, each inside its own transaction. A session
/// advisory lock prevents two instances from migrating at once.
/// Returns the versions applied by this call.
Future<List<String>> migrateUp(Pool<void> pool, Directory dir) async {
  final all = loadMigrations(dir);
  final appliedNow = <String>[];

  await pool.withConnection((conn) async {
    await conn.execute('SELECT pg_advisory_lock($_lockId)');
    try {
      await conn.execute(
        'CREATE TABLE IF NOT EXISTS schema_migrations ('
        ' version text PRIMARY KEY,'
        ' name text NOT NULL,'
        ' checksum text NOT NULL,'
        ' applied_at timestamptz NOT NULL DEFAULT now())',
      );
      final rows = await conn
          .execute('SELECT version, checksum FROM schema_migrations');
      final applied = {
        for (final r in rows) r[0]! as String: r[1]! as String,
      };

      for (final m in pendingMigrations(all, applied)) {
        _log.info('applying ${m.version}_${m.name}');
        await conn.runTx((tx) async {
          await tx.execute(m.sql, queryMode: QueryMode.simple);
          await tx.execute(
            r'INSERT INTO schema_migrations (version, name, checksum) VALUES ($1, $2, $3)',
            parameters: [m.version, m.name, m.checksum],
          );
        });
        appliedNow.add(m.version);
      }
    } finally {
      await conn.execute('SELECT pg_advisory_unlock($_lockId)');
    }
  });
  return appliedNow;
}
