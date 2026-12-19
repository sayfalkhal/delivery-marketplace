import 'dart:io';

import 'package:dm_server/shared/migrator.dart';
import 'package:test/test.dart';

MigrationFile _m(String version, String sql) =>
    MigrationFile.parse('${version}_x.sql', sql)!;

void main() {
  group('MigrationFile.parse', () {
    test('accepts NNNN_name.sql', () {
      final m = MigrationFile.parse('0001_baseline.sql', 'SELECT 1;')!;
      expect(m.version, '0001');
      expect(m.name, 'baseline');
    });

    test('ignores other files', () {
      expect(MigrationFile.parse('README.md', ''), isNull);
      expect(MigrationFile.parse('1_bad.sql', ''), isNull);
      expect(MigrationFile.parse('0001_Bad-Name.sql', ''), isNull);
    });
  });

  group('checksumOf', () {
    test('is stable and content-sensitive', () {
      expect(checksumOf('a'), checksumOf('a'));
      expect(checksumOf('a'), isNot(checksumOf('b')));
      expect(checksumOf('a'), hasLength(16));
    });
  });

  group('pendingMigrations', () {
    final all = [_m('0001', 'A'), _m('0002', 'B'), _m('0003', 'C')];

    test('returns only unapplied, in order', () {
      final pending = pendingMigrations(all, {'0001': checksumOf('A')});
      expect(pending.map((m) => m.version), ['0002', '0003']);
    });

    test('nothing pending when all applied', () {
      final applied = {for (final m in all) m.version: m.checksum};
      expect(pendingMigrations(all, applied), isEmpty);
    });

    test('rejects an edited, already-applied migration', () {
      expect(
        () => pendingMigrations(all, {'0001': 'deadbeefdeadbeef'}),
        throwsA(isA<MigrationException>()),
      );
    });

    test('rejects an applied migration whose file disappeared', () {
      expect(
        () => pendingMigrations(all, {'0009': 'x'}),
        throwsA(isA<MigrationException>()),
      );
    });
  });

  group('loadMigrations', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mig'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('sorts by version and skips non-migration files', () {
      File('${dir.path}/0002_b.sql').writeAsStringSync('B');
      File('${dir.path}/0001_a.sql').writeAsStringSync('A');
      File('${dir.path}/notes.txt').writeAsStringSync('x');
      expect(loadMigrations(dir).map((m) => m.version), ['0001', '0002']);
    });

    test('rejects duplicate versions', () {
      File('${dir.path}/0001_a.sql').writeAsStringSync('A');
      File('${dir.path}/0001_b.sql').writeAsStringSync('B');
      expect(() => loadMigrations(dir), throwsA(isA<MigrationException>()));
    });
  });
}
