import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'shared/errors.dart';
import 'shared/middleware.dart';

/// A named dependency probe used by `/ready` (e.g. database, redis).
typedef ReadinessCheck = Future<void> Function();

/// Builds the HTTP handler. Feature modules register their routers here as
/// they are added (see TASK_BACKLOG.md); each module exposes `Router get router`.
Handler buildHandler({
  Map<String, ReadinessCheck> readiness = const {},
}) {
  final router = Router()
    ..get('/health', (Request _) => jsonResponse({'status': 'ok'}))
    ..get('/ready', (Request request) async {
      final results = <String, String>{};
      var ok = true;
      for (final entry in readiness.entries) {
        try {
          await entry.value().timeout(const Duration(seconds: 2));
          results[entry.key] = 'ok';
        } catch (_) {
          results[entry.key] = 'unavailable';
          ok = false;
        }
      }
      return jsonResponse(
        {'status': ok ? 'ready' : 'not_ready', 'checks': results},
        status: ok ? 200 : 503,
      );
    })
    ..all('/<ignored|.*>',
        (Request _) => throw ApiException.notFound('Route not found'));

  return const Pipeline()
      .addMiddleware(requestIdMiddleware())
      .addMiddleware(accessLogMiddleware())
      .addMiddleware(errorMiddleware())
      .addHandler(router.call);
}
