import 'package:benapp/features/messages/domain/live_studio_lifecycle_policy.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiveStudioLifecyclePolicy', () {
    test('runs signaling and earnings refresh only while resumed', () {
      expect(
        LiveStudioLifecyclePolicy.shouldRunForegroundWork(
          AppLifecycleState.resumed,
        ),
        isTrue,
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        expect(
          LiveStudioLifecyclePolicy.shouldRunForegroundWork(state),
          isFalse,
          reason: '$state is not a foreground state',
        );
      }
    });

    test('keeps the host heartbeat lease while app is paused', () {
      for (final state in [
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        expect(
          LiveStudioLifecyclePolicy.shouldMaintainHostLease(state),
          isTrue,
          reason: '$state should retain the host lease where execution is allowed',
        );
      }
      expect(
        LiveStudioLifecyclePolicy.shouldMaintainHostLease(
          AppLifecycleState.detached,
        ),
        isFalse,
      );
    });
  });
}
