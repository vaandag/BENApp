import 'package:benapp/features/messages/domain/live_chat_polling_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiveChatPollingPolicy', () {
    test('normal polling remains below the per-user API read limit', () {
      expect(LiveChatPollingPolicy.serverReadsPerHour, 900);
      expect(LiveChatPollingPolicy.scheduledReadsPerHour, 600);
      expect(LiveChatPollingPolicy.keepsRateLimitHeadroom, isTrue);
    });

    test('rate limited reads back off to a slower interval', () {
      expect(
        LiveChatPollingPolicy.rateLimitedInterval,
        const Duration(seconds: 20),
      );
      expect(
        LiveChatPollingPolicy.rateLimitedInterval,
        greaterThan(LiveChatPollingPolicy.normalInterval),
      );
    });
  });
}
