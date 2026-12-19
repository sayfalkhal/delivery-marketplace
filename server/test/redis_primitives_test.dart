import 'package:dm_server/shared/redis/primitives.dart';
import 'package:dm_server/shared/redis/redis_exec.dart';
import 'package:test/test.dart';

/// In-memory fake implementing just the commands the primitives use.
class FakeRedis implements RedisExec {
  final data = <String, String>{};
  final ttlMs = <String, int>{};

  @override
  Future<Object?> send(List<Object> a) async {
    final cmd = a[0] as String;
    switch (cmd) {
      case 'INCR':
        final k = a[1] as String;
        final v = (int.tryParse(data[k] ?? '0') ?? 0) + 1;
        data[k] = '$v';
        return v;
      case 'PEXPIRE':
        ttlMs[a[1] as String] = a[2] as int;
        return 1;
      case 'PTTL':
        return ttlMs[a[1] as String] ?? -1;
      case 'SET':
        final k = a[1] as String;
        final nx = a.contains('NX');
        if (nx && data.containsKey(k)) return null;
        data[k] = a[2] as String;
        final i = a.indexOf('PX');
        if (i != -1) ttlMs[k] = a[i + 1] as int;
        return 'OK';
      case 'GET':
        return data[a[1] as String];
      case 'DEL':
        return data.remove(a[1] as String) == null ? 0 : 1;
      case 'EVAL':
        final k = a[3] as String;
        if (data[k] == a[4]) {
          data.remove(k);
          return 1;
        }
        return 0;
    }
    throw UnimplementedError(cmd);
  }
}

void main() {
  test('rate limiter allows up to the limit then blocks', () async {
    final rl = RateLimiter(FakeRedis(), limit: 3, window: const Duration(minutes: 1));
    for (var i = 0; i < 3; i++) {
      expect((await rl.hit('ip1')).allowed, isTrue);
    }
    final blocked = await rl.hit('ip1');
    expect(blocked.allowed, isFalse);
    expect(blocked.remaining, 0);
    expect(blocked.retryAfterSeconds, greaterThan(0));
    expect((await rl.hit('ip2')).allowed, isTrue, reason: 'keys are independent');
  });

  test('lock is exclusive and only the owner can release', () async {
    final lock = DistributedLock(FakeRedis());
    final t1 = await lock.acquire('order:1', const Duration(seconds: 5));
    expect(t1, isNotNull);
    expect(await lock.acquire('order:1', const Duration(seconds: 5)), isNull);
    expect(await lock.release('order:1', 'wrong-token'), isFalse);
    expect(await lock.release('order:1', t1!), isTrue);
    expect(await lock.acquire('order:1', const Duration(seconds: 5)), isNotNull);
  });

  test('synchronized returns null when busy and releases afterwards', () async {
    final lock = DistributedLock(FakeRedis());
    final r = await lock.synchronized('k', const Duration(seconds: 5), () async {
      expect(await lock.synchronized('k', const Duration(seconds: 5), () async => 1),
          isNull);
      return 42;
    });
    expect(r, 42);
    expect(await lock.acquire('k', const Duration(seconds: 5)), isNotNull);
  });

  test('cache remember computes once', () async {
    final cache = JsonCache(FakeRedis());
    var calls = 0;
    Future<Object> compute() async {
      calls++;
      return {'a': 1};
    }

    await cache.remember('x', const Duration(minutes: 1), compute);
    final v = await cache.remember('x', const Duration(minutes: 1), compute);
    expect(calls, 1);
    expect((v as Map)['a'], 1);
  });
}
