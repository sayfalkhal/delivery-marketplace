import 'package:dm_server/shared/jobs/job_queue.dart';
import 'package:test/test.dart';

void main() {
  test('retry delay grows exponentially and is capped at one hour', () {
    expect(retryDelay(1), const Duration(seconds: 5));
    expect(retryDelay(2), const Duration(seconds: 10));
    expect(retryDelay(3), const Duration(seconds: 20));
    expect(retryDelay(30), const Duration(hours: 1));
  });
}
