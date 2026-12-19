import 'package:postgres/postgres.dart';

/// Opens a connection pool from a `postgres://user:pass@host:port/db` URL.
Pool<void> openPool(String databaseUrl, {int maxConnections = 10}) {
  final uri = Uri.parse(databaseUrl);
  final userInfo = uri.userInfo.split(':');
  final endpoint = Endpoint(
    host: uri.host,
    port: uri.hasPort ? uri.port : 5432,
    database: uri.path.replaceFirst('/', ''),
    username: Uri.decodeComponent(userInfo.first),
    password: userInfo.length > 1 ? Uri.decodeComponent(userInfo[1]) : null,
  );
  final requireTls = uri.queryParameters['sslmode'] == 'require';
  return Pool.withEndpoints(
    [endpoint],
    settings: PoolSettings(
      maxConnectionCount: maxConnections,
      sslMode: requireTls ? SslMode.require : SslMode.disable,
    ),
  );
}

/// Readiness probe: succeeds if the database answers a trivial query.
Future<void> pingDatabase(Pool<void> pool) async {
  await pool.execute('SELECT 1');
}
