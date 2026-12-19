/// An error that maps to a specific HTTP status and a stable machine code.
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, {this.details});

  final int status;
  final String code;
  final String message;
  final Object? details;

  ApiException.badRequest(String message, {Object? details})
      : this(400, 'bad_request', message, details: details);
  ApiException.unauthorized([String message = 'Unauthorized'])
      : this(401, 'unauthorized', message);
  ApiException.forbidden([String message = 'Forbidden'])
      : this(403, 'forbidden', message);
  ApiException.notFound([String message = 'Not found'])
      : this(404, 'not_found', message);
  ApiException.conflict(String message)
      : this(409, 'conflict', message);

  Map<String, Object?> toJson(String requestId) => {
        'error': {
          'code': code,
          'message': message,
          if (details != null) 'details': details,
          'request_id': requestId,
        },
      };

  @override
  String toString() => 'ApiException($status, $code, $message)';
}
