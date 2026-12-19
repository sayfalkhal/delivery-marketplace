import 'package:redis/redis.dart';

/// Minimal command interface so logic (rate limit, locks, cache) can be tested
/// with an in-memory fake and run in production against real Redis.
abstract interface class RedisExec {
  Future<Object?> send(List<Object> args);
}

/// Production implementation over a single `redis` package connection.
class RedisClient implements RedisExec {
  RedisClient._(this._conn, this._cmd);

  final RedisConnection _conn;
  final Command _cmd;

  static Future<RedisClient> connect(String redisUrl) async {
    final uri = Uri.parse(redisUrl);
    final conn = RedisConnection();
    final cmd = await conn.connect(uri.host, uri.hasPort ? uri.port : 6379);
    if (uri.userInfo.isNotEmpty) {
      final parts = uri.userInfo.split(':');
      final password = parts.length > 1 ? parts[1] : parts[0];
      await cmd.send_object(['AUTH', password]);
    }
    return RedisClient._(conn, cmd);
  }

  @override
  Future<Object?> send(List<Object> args) => _cmd.send_object(args);

  /// A dedicated connection for pub/sub (a subscribed connection cannot run
  /// regular commands).
  static Future<PubSub> openPubSub(String redisUrl) async {
    final uri = Uri.parse(redisUrl);
    final cmd =
        await RedisConnection().connect(uri.host, uri.hasPort ? uri.port : 6379);
    if (uri.userInfo.isNotEmpty) {
      final parts = uri.userInfo.split(':');
      await cmd.send_object(['AUTH', parts.length > 1 ? parts[1] : parts[0]]);
    }
    return PubSub(cmd);
  }

  Future<void> close() async {
    await _conn.close();
  }
}
