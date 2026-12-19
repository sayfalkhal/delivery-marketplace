import 'dart:async';
import 'dart:io';

/// Worker entrypoint. PLACEHOLDER until T008 (outbox + jobs): it only keeps
/// the process alive so the container topology in docker-compose is valid.
/// It processes no jobs yet; do not rely on it for any feature.
Future<void> main() async {
  stdout.writeln('worker: started (no job processors registered until T008)');
  final done = Completer<void>();
  ProcessSignal.sigint.watch().listen((_) => done.complete());
  ProcessSignal.sigterm.watch().listen((_) => done.complete());
  await done.future;
  stdout.writeln('worker: stopped');
}
