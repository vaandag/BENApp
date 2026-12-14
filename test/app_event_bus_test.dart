import 'package:benapp/core/events/app_event.dart';
import 'package:benapp/core/events/app_event_bus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEventBus', () {
    test('publishes typed session lifecycle events', () async {
      final bus = AppEventBus();
      final received = bus.on<SessionChanged>().first;
      final event = SessionChanged(
        previousUserId: null,
        currentUserId: 42,
        reason: SessionChangeReason.authenticated,
      );

      bus.publish(event);

      expect(await received, same(event));
      await bus.dispose();
    });

    test('replays the active session to late subscribers', () async {
      final bus = AppEventBus();
      final event = SessionChanged(
        previousUserId: null,
        currentUserId: 42,
        reason: SessionChangeReason.restored,
      );
      bus.publish(event);

      await expectLater(bus.watchSession(), emits(event));
      await bus.dispose();
    });

    test('keeps sign-out events scoped to the account that ended', () async {
      final bus = AppEventBus();
      final received = bus.forAccount(42).first;
      final event = SessionChanged(
        previousUserId: 42,
        currentUserId: null,
        reason: SessionChangeReason.signedOut,
      );

      bus.publish(event);

      final actual = await received;
      expect(actual, same(event));
      expect(actual.accountUserId, 42);
      expect((actual as SessionChanged).isAuthenticated, isFalse);
      await bus.dispose();
    });

    test('does not deliver events after disposal', () async {
      final bus = AppEventBus();
      await bus.dispose();

      expect(
        () => bus.publish(
          SessionChanged(
            previousUserId: null,
            currentUserId: null,
            reason: SessionChangeReason.noActiveSession,
          ),
        ),
        throwsStateError,
      );
    });
  });
}
