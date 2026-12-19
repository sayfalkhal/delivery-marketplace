import 'dart:io';

import 'package:dm_server/shared/db.dart';
import 'package:dm_server/shared/migrator.dart';
import 'package:logging/logging.dart';

/// Usage: `migrate up [migrations_dir]`
/// Reads DATABASE_URL. Default directory: ./migrations, then /app/migrations.
Future<void> main(List<String> args) async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((r) => stdout.writeln('${r.level.name} ${r.message}'));

  if (args.isEmpty || args.first != 'up') {
    stderr.writeln('usage: migrate up [migrations_dir]');
    exit(64);
  }
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    stderr.writeln('DATABASE_URL is required');
    exit(78);
  }
  final dirPath = args.length > 1
      ? args[1]
      : (Directory('migrations').existsSync() ? 'migrations' : '/app/migrations');

  final pool = openPool(url, maxConnections: 2);
  try {
    final applied = await migrateUp(pool, Directory(dirPath));
    stdout.writeln(applied.isEmpty
        ? 'database is up to date'
        : 'applied: ${applied.join(', ')}');
  } on MigrationException catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  } finally {
    await pool.close();
  }
}
