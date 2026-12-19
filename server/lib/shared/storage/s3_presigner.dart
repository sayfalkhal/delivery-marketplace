import 'dart:convert';

import 'package:crypto/crypto.dart';

/// AWS Signature V4 query-string presigning (works with any S3-compatible store).

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _hmac(List<int> key, String data) =>
    Hmac(sha256, key).convert(utf8.encode(data)).bytes;

/// RFC 3986 percent-encoding as required by SigV4 (unreserved: A-Z a-z 0-9 - _ . ~).
String sigV4Encode(String s, {bool keepSlash = false}) {
  final out = StringBuffer();
  for (final c in utf8.encode(s)) {
    final unreserved = (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5a) ||
        (c >= 0x61 && c <= 0x7a) ||
        c == 0x2d ||
        c == 0x2e ||
        c == 0x5f ||
        c == 0x7e;
    if (unreserved || (keepSlash && c == 0x2f)) {
      out.writeCharCode(c);
    } else {
      out.write('%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

String _amzDate(DateTime t) {
  final u = t.toUtc();
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  return '${p(u.year, 4)}${p(u.month)}${p(u.day)}T${p(u.hour)}${p(u.minute)}${p(u.second)}Z';
}

/// Low-level presign. [path] must be the unencoded absolute object path
/// (e.g. `/bucket/key.jpg`). Returns the full presigned URL.
String presignUrl({
  required String method,
  required String scheme,
  required String host, // include :port when non-default
  required String path,
  required String accessKey,
  required String secretKey,
  required String region,
  required DateTime now,
  required int expiresSeconds,
  String service = 's3',
}) {
  final amz = _amzDate(now);
  final date = amz.substring(0, 8);
  final scope = '$date/$region/$service/aws4_request';

  final query = <String, String>{
    'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
    'X-Amz-Credential': '$accessKey/$scope',
    'X-Amz-Date': amz,
    'X-Amz-Expires': '$expiresSeconds',
    'X-Amz-SignedHeaders': 'host',
  };
  final keys = query.keys.toList()..sort();
  final canonicalQuery =
      keys.map((k) => '${sigV4Encode(k)}=${sigV4Encode(query[k]!)}').join('&');
  final canonicalPath = sigV4Encode(path, keepSlash: true);

  final canonicalRequest = [
    method,
    canonicalPath,
    canonicalQuery,
    'host:$host\n',
    'host',
    'UNSIGNED-PAYLOAD',
  ].join('\n');

  final stringToSign = [
    'AWS4-HMAC-SHA256',
    amz,
    scope,
    _hex(sha256.convert(utf8.encode(canonicalRequest)).bytes),
  ].join('\n');

  var key = utf8.encode('AWS4$secretKey');
  for (final part in [date, region, service, 'aws4_request']) {
    key = _hmac(key, part);
  }
  final signature = _hex(_hmac(key, stringToSign));

  return '$scheme://$host$canonicalPath?$canonicalQuery&X-Amz-Signature=$signature';
}

/// Path-style presigner bound to one bucket (MinIO and most S3-compatible stores).
class S3Presigner {
  S3Presigner({
    required this.endpoint,
    required this.accessKey,
    required this.secretKey,
    required this.bucket,
    this.region = 'us-east-1',
  });

  final Uri endpoint;
  final String accessKey;
  final String secretKey;
  final String bucket;
  final String region;

  String _host() {
    final defaultPort = endpoint.scheme == 'https' ? 443 : 80;
    return (endpoint.hasPort && endpoint.port != defaultPort)
        ? '${endpoint.host}:${endpoint.port}'
        : endpoint.host;
  }

  String _url(String method, String key, Duration expires, DateTime? now) {
    if (expires.inSeconds < 1 || expires.inSeconds > 604800) {
      throw ArgumentError('expires must be between 1s and 7 days');
    }
    if (key.isEmpty || key.startsWith('/') || key.contains('..')) {
      throw ArgumentError('invalid object key');
    }
    return presignUrl(
      method: method,
      scheme: endpoint.scheme,
      host: _host(),
      path: '/$bucket/$key',
      accessKey: accessKey,
      secretKey: secretKey,
      region: region,
      now: now ?? DateTime.now().toUtc(),
      expiresSeconds: expires.inSeconds,
    );
  }

  String presignPut(String key,
          {Duration expires = const Duration(minutes: 10), DateTime? now}) =>
      _url('PUT', key, expires, now);

  String presignGet(String key,
          {Duration expires = const Duration(minutes: 10), DateTime? now}) =>
      _url('GET', key, expires, now);
}
