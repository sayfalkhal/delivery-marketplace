import 'dart:convert';

import 'package:dm_server/app.dart';
import 'package:dm_server/shared/config.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

Future<Map<String, dynamic>> _body(Response r) async =>
    jsonDecode(await r.readAsString()) as Map<String, dynamic>;

void main() {
  group('health and readiness', () {
    test('/health returns ok with a request id header', () async {
      final h = buildHandler();
      final r = await h(Request('GET', Uri.parse('http://x/health')));
      expect(r.statusCode, 200);
      expect(r.headers['x-request-id'], isNotEmpty);
      expect((await _body(r))['status'], 'ok');
    });

    test('/ready is 200 when all checks pass', () async {
      final h = buildHandler(readiness: {'database': () async {}});
      final r = await h(Request('GET', Uri.parse('http://x/ready')));
      expect(r.statusCode, 200);
    });

    test('/ready is 503 when a check fails', () async {
      final h = buildHandler(
          readiness: {'database': () async => throw StateError('down')});
      final r = await h(Request('GET', Uri.parse('http://x/ready')));
      expect(r.statusCode, 503);
      expect((await _body(r))['checks']['database'], 'unavailable');
    });
  });

  group('errors', () {
    test('unknown route yields uniform 404 JSON with request id', () async {
      final h = buildHandler();
      final r = await h(Request('GET', Uri.parse('http://x/nope')));
      expect(r.statusCode, 404);
      final err = (await _body(r))['error'] as Map<String, dynamic>;
      expect(err['code'], 'not_found');
      expect(err['request_id'], r.headers['x-request-id']);
    });

    test('well-formed incoming request id is preserved', () async {
      final h = buildHandler();
      final r = await h(Request('GET', Uri.parse('http://x/health'),
          headers: {'x-request-id': 'abc12345-def'}));
      expect(r.headers['x-request-id'], 'abc12345-def');
    });
  });

  group('config', () {
    final base = {
      'DATABASE_URL': 'postgres://u:p@h/db',
      'REDIS_URL': 'redis://h',
      'S3_ENDPOINT': 'http://h',
      'S3_ACCESS_KEY': 'a',
      'S3_SECRET_KEY': 'b',
      'S3_BUCKET': 'c',
      'JWT_SECRET': 'short',
    };

    test('reports all missing variables together', () {
      expect(
        () => AppConfig.fromEnvironment({}),
        throwsA(isA<ConfigException>()
            .having((e) => e.message, 'message', contains('DATABASE_URL'))
            .having((e) => e.message, 'message', contains('JWT_SECRET'))),
      );
    });

    test('rejects a short JWT secret in production', () {
      expect(
        () => AppConfig.fromEnvironment({...base, 'APP_ENV': 'production'}),
        throwsA(isA<ConfigException>()),
      );
    });

    test('accepts valid development config', () {
      expect(AppConfig.fromEnvironment(base).port, 8080);
    });
  });
}
