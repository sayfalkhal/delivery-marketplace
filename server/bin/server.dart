import 'dart:io';

import 'package:dm_server/app.dart';
import 'package:dm_server/shared/config.dart';
import 'package:dm_server/shared/db.dart';
import 'package:dm_server/shared/redis/redis_exec.dart';
import 'package:logging/logging.dart';
import 'package:shelf/shelf_io.dart' as io;

Future<void> main() async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((r) {
    stdout.writeln('${r.time.toUtc().toIso8601String()} ${r.level.name} '
        '${r.loggerName} ${r.message}'
        '${r.error != null ? ' error=${r.error}' : ''}');
  });

  final AppConfig config;
  try {
    config = AppConfig.fromEnvironment(Platform.environment);
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exit(78); // EX_CONFIG
  }

  final pool = openPool(config.databaseUrl);
  final redis = await RedisClient.connect(config.redisUrl);
  final handler = buildHandler(readiness: {
    'database': () => pingDatabase(pool),
    'redis': () async {
      final pong = await redis.send(['PING']);
      if (pong != 'PONG') throw StateError('redis ping failed');
    },
  });

  final server = await io.serve(handler, InternetAddress.anyIPv4, config.port);
  Logger('server').info('listening on :${server.port} env=${config.env}');

  Future<void> shutdown(ProcessSignal _) async {
    Logger('server').info('shutting down');
    await server.close(force: false);
    await pool.close();
    await redis.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen(shutdown);
  ProcessSignal.sigterm.watch().listen(shutdown);
}
