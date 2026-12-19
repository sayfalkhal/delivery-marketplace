import 'dart:math';

import 'package:postgres/postgres.dart';

class Job {
  Job(this.id, this.kind, this.payload, this.attempts, this.maxAttempts);
  final String id;
  final String kind;
  final Map<String, Object?> payload;
  final int attempts;
  final int maxAttempts;
}

/// Exponential backoff: 5s, 10s, 20s ... capped at 1 hour.
Duration retryDelay(int attempts) {
  final seconds = min(3600, 5 * pow(2, max(0, attempts - 1)).toInt());
  return Duration(seconds: seconds);
}

/// PostgreSQL-backed queue. Safe with many workers: claiming uses
/// `FOR UPDATE SKIP LOCKED`, so a job is handed to exactly one worker.
class JobQueue {
  JobQueue(this._db);

  final Session _db;

  Future<String> enqueue(
    String kind,
    Map<String, Object?> payload, {
    DateTime? runAt,
    int maxAttempts = 5,
  }) async {
    final r = await _db.execute(
      r'INSERT INTO jobs (kind, payload, run_at, max_attempts) '
      r'VALUES ($1, $2, COALESCE($3, now()), $4) RETURNING id',
      parameters: [
        kind,
        TypedValue(Type.jsonb, payload),
        runAt?.toUtc(),
        maxAttempts,
      ],
    );
    return r.first[0].toString();
  }

  /// Claims the next due job, or returns null if none.
  Future<Job?> claim() async {
    final r = await _db.execute(
      'UPDATE jobs SET status = \'running\', locked_at = now(), attempts = attempts + 1 '
      'WHERE id = ('
      '  SELECT id FROM jobs WHERE status = \'queued\' AND run_at <= now() '
      '  ORDER BY run_at FOR UPDATE SKIP LOCKED LIMIT 1'
      ') RETURNING id, kind, payload, attempts, max_attempts',
    );
    if (r.isEmpty) return null;
    final row = r.first;
    return Job(
      row[0].toString(),
      row[1]! as String,
      Map<String, Object?>.from(row[2]! as Map),
      row[3]! as int,
      row[4]! as int,
    );
  }

  Future<void> complete(String id) async {
    await _db.execute(
      r"UPDATE jobs SET status = 'done', locked_at = NULL, last_error = NULL WHERE id = $1",
      parameters: [id],
    );
  }

  /// Marks the attempt failed: retries with backoff, or fails permanently
  /// once [Job.maxAttempts] is reached.
  Future<void> fail(Job job, Object error) async {
    final permanent = job.attempts >= job.maxAttempts;
    await _db.execute(
      r'UPDATE jobs SET status = $2, locked_at = NULL, last_error = $3, '
      r'run_at = now() + ($4 * interval \'1 second\') WHERE id = $1',
      parameters: [
        job.id,
        permanent ? 'failed' : 'queued',
        error.toString(),
        retryDelay(job.attempts).inSeconds,
      ],
    );
  }

  /// Returns jobs stuck in `running` (worker crashed) to the queue.
  Future<int> requeueStuck(Duration olderThan) async {
    final r = await _db.execute(
      r"UPDATE jobs SET status = 'queued', locked_at = NULL "
      r"WHERE status = 'running' AND locked_at < now() - ($1 * interval '1 second')",
      parameters: [olderThan.inSeconds],
    );
    return r.affectedRows;
  }
}
