import 'dart:async';
import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:redis/redis.dart' show PubSub;
import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../redis/redis_exec.dart';

final _log = Logger('realtime');

/// A message fanned out across all server instances.
class RealtimeMessage {
  RealtimeMessage(this.topic, this.data);
  final String topic;
  final Object? data;

  String encode() => jsonEncode({'topic': topic, 'data': data});

  static RealtimeMessage? decode(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is Map && m['topic'] is String) {
        return RealtimeMessage(m['topic'] as String, m['data']);
      }
    } catch (_) {}
    return null;
  }
}

/// Cross-instance transport. Redis in production, in-memory in tests.
abstract interface class Broadcaster {
  Stream<RealtimeMessage> get incoming;
  Future<void> publish(RealtimeMessage message);
}

class InMemoryBroadcaster implements Broadcaster {
  final _ctrl = StreamController<RealtimeMessage>.broadcast(sync: true);
  @override
  Stream<RealtimeMessage> get incoming => _ctrl.stream;
  @override
  Future<void> publish(RealtimeMessage message) async => _ctrl.add(message);
}

/// Redis pub/sub transport so every server instance sees every message.
class RedisBroadcaster implements Broadcaster {
  RedisBroadcaster({required RedisExec publisher, required PubSub subscriber, this.channel = 'rt'})
      : _publisher = publisher {
    subscriber.subscribe([channel]);
    subscriber.getStream().listen((event) {
      // event shape: ['message', channel, payload]
      if (event is List && event.length >= 3 && event[0] == 'message') {
        final msg = RealtimeMessage.decode(event[2].toString());
        if (msg != null) _ctrl.add(msg);
      }
    });
  }

  final RedisExec _publisher;
  final String channel;
  final _ctrl = StreamController<RealtimeMessage>.broadcast();

  @override
  Stream<RealtimeMessage> get incoming => _ctrl.stream;

  @override
  Future<void> publish(RealtimeMessage message) async {
    await _publisher.send(['PUBLISH', channel, message.encode()]);
  }
}

/// One connected client.
abstract interface class RealtimeConnection {
  String get userId;
  Set<String> get topics;
  void send(String text);
}

typedef TopicAuthorizer = Future<bool> Function(String userId, String topic);

/// Tracks connections per instance and routes messages to subscribers.
class RealtimeHub {
  RealtimeHub({required this.broadcaster, required this.authorize}) {
    _sub = broadcaster.incoming.listen(_deliverLocal);
  }

  final Broadcaster broadcaster;
  final TopicAuthorizer authorize;
  final _connections = <RealtimeConnection>{};
  late final StreamSubscription<RealtimeMessage> _sub;

  int get connectionCount => _connections.length;

  void add(RealtimeConnection c) => _connections.add(c);
  void remove(RealtimeConnection c) => _connections.remove(c);

  /// Publishes to every instance (including this one) via the broadcaster.
  Future<void> publish(String topic, Object? data) =>
      broadcaster.publish(RealtimeMessage(topic, data));

  /// Handles a client frame: `{"op":"subscribe"|"unsubscribe","topic":"..."}`.
  Future<void> handleClientFrame(RealtimeConnection c, String raw) async {
    Object? frame;
    try {
      frame = jsonDecode(raw);
    } catch (_) {
      c.send(jsonEncode({'error': 'invalid_json'}));
      return;
    }
    if (frame is! Map || frame['topic'] is! String || frame['op'] is! String) {
      c.send(jsonEncode({'error': 'invalid_frame'}));
      return;
    }
    final topic = frame['topic'] as String;
    switch (frame['op']) {
      case 'subscribe':
        if (await authorize(c.userId, topic)) {
          c.topics.add(topic);
          c.send(jsonEncode({'ok': 'subscribed', 'topic': topic}));
        } else {
          c.send(jsonEncode({'error': 'forbidden', 'topic': topic}));
        }
      case 'unsubscribe':
        c.topics.remove(topic);
        c.send(jsonEncode({'ok': 'unsubscribed', 'topic': topic}));
      default:
        c.send(jsonEncode({'error': 'unknown_op'}));
    }
  }

  void _deliverLocal(RealtimeMessage m) {
    final text = m.encode();
    for (final c in _connections.toList()) {
      if (c.topics.contains(m.topic)) {
        try {
          c.send(text);
        } catch (e) {
          _log.warning('send failed, dropping connection: $e');
          _connections.remove(c);
        }
      }
    }
  }

  Future<void> dispose() => _sub.cancel();

  /// Returns a shelf handler for `GET /v1/ws`. [authenticate] resolves the user
  /// from the request (token in header or query) or returns null → 401.
  Handler handler(Future<String?> Function(Request) authenticate) {
    return (Request request) async {
      final userId = await authenticate(request);
      if (userId == null) return Response(401, body: 'unauthorized');
      return webSocketHandler((WebSocketChannel ch, String? _) {
        final conn = _WsConnection(userId, ch);
        add(conn);
        ch.stream.listen(
          (frame) => handleClientFrame(conn, frame.toString()),
          onDone: () => remove(conn),
          onError: (_) => remove(conn),
        );
      })(request);
    };
  }
}

class _WsConnection implements RealtimeConnection {
  _WsConnection(this.userId, this._channel);
  @override
  final String userId;
  final WebSocketChannel _channel;
  @override
  final Set<String> topics = {};
  @override
  void send(String text) => _channel.sink.add(text);
}
