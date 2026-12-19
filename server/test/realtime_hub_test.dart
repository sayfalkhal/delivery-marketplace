import 'dart:convert';

import 'package:dm_server/shared/realtime/hub.dart';
import 'package:test/test.dart';

class FakeConn implements RealtimeConnection {
  FakeConn(this.userId);
  @override
  final String userId;
  @override
  final Set<String> topics = {};
  final sent = <String>[];
  @override
  void send(String text) => sent.add(text);
}

void main() {
  late InMemoryBroadcaster bus;
  late RealtimeHub instanceA;
  late RealtimeHub instanceB;

  setUp(() {
    bus = InMemoryBroadcaster(); // shared bus simulates Redis between instances
    Future<bool> authz(String user, String topic) async =>
        topic == 'user:$user' || topic == 'public';
    instanceA = RealtimeHub(broadcaster: bus, authorize: authz);
    instanceB = RealtimeHub(broadcaster: bus, authorize: authz);
  });

  tearDown(() async {
    await instanceA.dispose();
    await instanceB.dispose();
  });

  test('message published on instance A reaches a client on instance B', () async {
    final client = FakeConn('u1');
    instanceB.add(client);
    await instanceB.handleClientFrame(
        client, jsonEncode({'op': 'subscribe', 'topic': 'user:u1'}));

    await instanceA.publish('user:u1', {'hello': 'world'});

    final delivered = client.sent
        .map((s) => jsonDecode(s) as Map<String, dynamic>)
        .where((m) => m.containsKey('data'))
        .toList();
    expect(delivered, hasLength(1));
    expect(delivered.single['data'], {'hello': 'world'});
  });

  test('subscription to another user\'s topic is refused', () async {
    final client = FakeConn('u1');
    instanceA.add(client);
    await instanceA.handleClientFrame(
        client, jsonEncode({'op': 'subscribe', 'topic': 'user:u2'}));
    expect(client.topics, isEmpty);
    expect(jsonDecode(client.sent.single)['error'], 'forbidden');

    await instanceA.publish('user:u2', 'secret');
    expect(client.sent.where((s) => s.contains('secret')), isEmpty);
  });

  test('unsubscribed or removed clients get nothing', () async {
    final client = FakeConn('u1');
    instanceA.add(client);
    await instanceA.handleClientFrame(
        client, jsonEncode({'op': 'subscribe', 'topic': 'public'}));
    await instanceA.handleClientFrame(
        client, jsonEncode({'op': 'unsubscribe', 'topic': 'public'}));
    await instanceA.publish('public', 1);
    expect(client.sent.where((s) => s.contains('"data"')), isEmpty);

    instanceA.remove(client);
    expect(instanceA.connectionCount, 0);
  });

  test('malformed frames get an error, not a crash', () async {
    final client = FakeConn('u1');
    instanceA.add(client);
    await instanceA.handleClientFrame(client, 'not json');
    await instanceA.handleClientFrame(client, jsonEncode({'op': 1}));
    expect(client.sent, hasLength(2));
  });
}
