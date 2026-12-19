import 'package:dm_server/shared/storage/s3_presigner.dart';
import 'package:test/test.dart';

void main() {
  test('matches the official AWS SigV4 presigned GET example', () {
    final url = presignUrl(
      method: 'GET',
      scheme: 'https',
      host: 'examplebucket.s3.amazonaws.com',
      path: '/test.txt',
      accessKey: 'AKIAIOSFODNN7EXAMPLE',
      secretKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
      region: 'us-east-1',
      now: DateTime.utc(2013, 5, 24),
      expiresSeconds: 86400,
    );
    expect(
      url,
      contains('X-Amz-Signature='
          'aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404'),
    );
  });

  group('S3Presigner', () {
    final p = S3Presigner(
      endpoint: Uri.parse('http://minio:9000'),
      accessKey: 'a',
      secretKey: 'b',
      bucket: 'dm-media',
    );

    test('uses path-style URL with port', () {
      final u = p.presignPut('products/1.jpg', now: DateTime.utc(2026, 1, 1));
      expect(u, startsWith('http://minio:9000/dm-media/products/1.jpg?'));
      expect(u, contains('X-Amz-Expires=600'));
    });

    test('rejects traversal, absolute keys and bad expiry', () {
      expect(() => p.presignGet('../x'), throwsArgumentError);
      expect(() => p.presignGet('/x'), throwsArgumentError);
      expect(() => p.presignGet('x', expires: Duration.zero), throwsArgumentError);
      expect(() => p.presignGet('x', expires: const Duration(days: 8)),
          throwsArgumentError);
    });

    test('encodes unicode keys', () {
      final u = p.presignGet('متجر/صورة.jpg', now: DateTime.utc(2026, 1, 1));
      expect(u, isNot(contains('متجر')));
      expect(u, contains('%D9%85'));
    });
  });
}
