import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import 'errors.dart';

const requestIdContextKey = 'request_id';
const _uuid = Uuid();
final _log = Logger('http');

/// Returns the request id attached by [requestIdMiddleware].
String requestIdOf(Request request) =>
    (request.context[requestIdContextKey] as String?) ?? 'unknown';

/// Assigns a request id (honouring a well-formed incoming `X-Request-Id`) and
/// echoes it on the response.
Middleware requestIdMiddleware() => (inner) => (request) async {
      final incoming = request.headers['x-request-id'];
      final id = (incoming != null && RegExp(r'^[A-Za-z0-9\-]{8,64}$').hasMatch(incoming))
          ? incoming
          : _uuid.v4();
      final response =
          await inner(request.change(context: {requestIdContextKey: id}));
      return response.change(headers: {'x-request-id': id});
    };

/// Converts exceptions to a uniform JSON error body. Unknown errors are logged
/// with the request id and returned as an opaque 500 (no internals leaked).
Middleware errorMiddleware() => (inner) => (request) async {
      try {
        return await inner(request);
      } on ApiException catch (e) {
        return _json(e.status, e.toJson(requestIdOf(request)));
      } catch (e, st) {
        _log.severe('unhandled error request_id=${requestIdOf(request)}', e, st);
        return _json(
          500,
          ApiException(500, 'internal_error', 'Internal server error')
              .toJson(requestIdOf(request)),
        );
      }
    };

/// Structured one-line JSON access log.
Middleware accessLogMiddleware() => (inner) => (request) async {
      final sw = Stopwatch()..start();
      final response = await inner(request);
      sw.stop();
      _log.info(jsonEncode({
        'request_id': requestIdOf(request),
        'method': request.method,
        'path': request.requestedUri.path,
        'status': response.statusCode,
        'ms': sw.elapsedMilliseconds,
      }));
      return response;
    };

Response _json(int status, Object body) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Response jsonResponse(Object body, {int status = 200}) => _json(status, body);
