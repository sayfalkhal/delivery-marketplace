import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'redis_exec.dart';

/// Fixed-window rate limiter: at most [limit] hits per [window] per key.
class RateLimiter {
  RateLimiter(this._redis, {required this.limit, required this.window, this.prefix = 'rl'});

  final RedisExec _redis;
  final int limit;
  final Duration window;
  final String prefix;

  /// Records a hit. Returns whether it is allowed plus seconds until reset.
  Future<RateDecision> hit(String key) async {
    final k = '$prefix:$key';
    final count = (await _redis.send(['INCR', k]) as int);
    if (count == 1) {
      await _redis.send(['PEXPIRE', k, window.inMilliseconds]);
    }
    final ttlMs = (await _redis.send(['PTTL', k]) as int);
    if (ttlMs < 0) {
      // Key lost its TTL (crash between INCR and PEXPIRE): repair it.
      await _redis.send(['PEXPIRE', k, window.inMilliseconds]);
    }
    return RateDecision(
      allowed: count <= limit,
      remaining: count >= limit ? 0 : limit - count,
      retryAfterSeconds: ttlMs < 0 ? window.inSeconds : (ttlMs / 1000).ceil(),
    );
  }
}

class RateDecision {
  RateDecision({
    required this.allowed,
    required this.remaining,
    required this.retryAfterSeconds,
  });
  final bool allowed;
  final int remaining;
  final int retryAfterSeconds;
}

/// Single-instance Redis lock (SET NX PX) with safe, token-checked release.
class DistributedLock {
  DistributedLock(this._redis, {this.prefix = 'lock'});

  final RedisExec _redis;
  final String prefix;
  static const _uuid = Uuid();

  static const _releaseScript =
      "if redis.call('get', KEYS[1]) == ARGV[1] then "
      "return redis.call('del', KEYS[1]) else return 0 end";

  /// Returns a token if acquired, null if someone else holds the lock.
  Future<String?> acquire(String name, Duration ttl) async {
    final token = _uuid.v4();
    final r = await _redis
        .send(['SET', '$prefix:$name', token, 'NX', 'PX', ttl.inMilliseconds]);
    return r == 'OK' ? token : null;
  }

  Future<bool> release(String name, String token) async {
    final r = await _redis.send(['EVAL', _releaseScript, 1, '$prefix:$name', token]);
    return r == 1;
  }

  /// Runs [body] while holding the lock; returns null if the lock is busy.
  Future<T?> synchronized<T>(
      String name, Duration ttl, Future<T> Function() body) async {
    final token = await acquire(name, ttl);
    if (token == null) return null;
    try {
      return await body();
    } finally {
      await release(name, token);
    }
  }
}

/// JSON cache with TTL.
class JsonCache {
  JsonCache(this._redis, {this.prefix = 'cache'});

  final RedisExec _redis;
  final String prefix;

  Future<Object?> get(String key) async {
    final raw = await _redis.send(['GET', '$prefix:$key']);
    return raw == null ? null : jsonDecode(raw as String);
  }

  Future<void> set(String key, Object value, Duration ttl) async {
    await _redis.send(
        ['SET', '$prefix:$key', jsonEncode(value), 'PX', ttl.inMilliseconds]);
  }

  Future<void> delete(String key) async {
    await _redis.send(['DEL', '$prefix:$key']);
  }

  /// Returns the cached value or computes, stores and returns it.
  Future<Object?> remember(
      String key, Duration ttl, Future<Object> Function() compute) async {
    final hit = await get(key);
    if (hit != null) return hit;
    final value = await compute();
    await set(key, value, ttl);
    return value;
  }
}
