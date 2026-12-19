import 'dart:async';
import 'dart:io';

import 'package:dm_server/shared/config.dart';
import 'package:dm_server/shared/db.dart';
import 'package:dm_server/shared/jobs/job_queue.dart';
import 'package:dm_server/shared/jobs/outbox.dart';
import 'package:dm_server/shared/realtime/hub.dart';
import 'package:dm_server/shared/redis/redis_exec.dart';
import 'package:logging/logging.dart';

/// Job handlers by kind. Feature modules register theirs here
/// (e.g. `image.process` from T202). A job with no handler fails loudly.
final Map<String, Future<void> Function(Job)> jobHandlers = {};

Future<void> main() async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((r) => stdout.writeln(
      '${r.time.toUtc().toIso8601String()} ${r.level.name} ${r.loggerName} ${r.message}'
      '${r.error != null ? ' error=${r.error}' : ''}'));
  final log = Logger('worker');

  final AppConfig config;
  try {
    config = AppConfig.fromEnvironment(Platform.environment);
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exit(78);
  }

  final pool = openPool(config.databaseUrl, maxConnections: 4);
  final redis = await RedisClient.connect(config.redisUrl);
  final queue = JobQueue(pool);
  final outbox = OutboxPublisher(pool, (topic, payload) async {
    await redis.send(['PUBLISH', 'rt', RealtimeMessage(topic, payload).encode()]);
  });

  var running = true;
  ProcessSignal.sigint.watch().listen((_) => running = false);
  ProcessSignal.sigterm.watch().listen((_) => running = false);
  log.info('started');

  var lastSweep = DateTime.now();
  while (running) {
    var didWork = false;
    try {
      didWork = await outbox.publishBatch() > 0;

      final job = await queue.claim();
      if (job != null) {
        didWork = true;
        final handler = jobHandlers[job.kind];
        try {
          if (handler == null) throw StateError('no handler for job kind ${job.kind}');
          await handler(job);
          await queue.complete(job.id);
        } catch (e) {
          log.warning('job ${job.id} (${job.kind}) failed: $e');
          await queue.fail(job, e);
        }
      }

      if (DateTime.now().difference(lastSweep) > const Duration(minutes: 1)) {
        final n = await queue.requeueStuck(const Duration(minutes: 10));
        if (n > 0) log.warning('requeued $n stuck jobs');
        lastSweep = DateTime.now();
      }
    } catch (e, st) {
      log.severe('loop error', e, st);
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (!didWork) await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  log.info('stopping');
  await redis.close();
  await pool.close();
}
