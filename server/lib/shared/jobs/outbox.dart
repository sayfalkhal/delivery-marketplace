import 'package:postgres/postgres.dart';

/// Writes an event inside the caller's transaction, so the event exists if and
/// only if the business change commits.
Future<void> writeOutbox(
  Session tx,
  String topic,
  Map<String, Object?> payload,
) async {
  await tx.execute(
    r'INSERT INTO outbox_events (topic, payload) VALUES ($1, $2)',
    parameters: [topic, TypedValue(Type.jsonb, payload)],
  );
}

typedef OutboxSink = Future<void> Function(String topic, Object? payload);

/// Publishes unpublished events in id order. Delivery is at-least-once:
/// consumers must be idempotent.
class OutboxPublisher {
  OutboxPublisher(this._pool, this._sink);

  final Pool<void> _pool;
  final OutboxSink _sink;

  /// Publishes up to [limit] events; returns how many were published.
  Future<int> publishBatch({int limit = 100}) {
    return _pool.runTx((tx) async {
      final rows = await tx.execute(
        r'SELECT id, topic, payload FROM outbox_events '
        r'WHERE published_at IS NULL ORDER BY id '
        r'FOR UPDATE SKIP LOCKED LIMIT $1',
        parameters: [limit],
      );
      var published = 0;
      for (final row in rows) {
        final id = row[0]! as int;
        try {
          await _sink(row[1]! as String, row[2]);
          await tx.execute(
            r'UPDATE outbox_events SET published_at = now(), attempts = attempts + 1 WHERE id = $1',
            parameters: [id],
          );
          published++;
        } catch (e) {
          await tx.execute(
            r'UPDATE outbox_events SET attempts = attempts + 1, last_error = $2 WHERE id = $1',
            parameters: [id, e.toString()],
          );
          break; // preserve ordering: stop at the first failure
        }
      }
      return published;
    });
  }
}
