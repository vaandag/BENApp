import 'package:benapp/features/messages/domain/live_peer_recovery_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LivePeerRecoveryPolicy', () {
    test('keeps a peer during transient disconnected state', () {
      expect(
        LivePeerRecoveryPolicy.classify('RTCPeerConnectionStateDisconnected'),
        LivePeerRecoveryAction.waitForRecovery,
      );
      expect(
        LivePeerRecoveryPolicy.disconnectGracePeriod,
        const Duration(seconds: 8),
      );
    });

    test('recognizes connected and completed ICE states', () {
      expect(
        LivePeerRecoveryPolicy.classify('RTCPeerConnectionStateConnected'),
        LivePeerRecoveryAction.connected,
      );
      expect(
        LivePeerRecoveryPolicy.classify('RTCIceConnectionStateCompleted'),
        LivePeerRecoveryAction.connected,
      );
    });

    test('retries terminal failed or closed peers', () {
      expect(
        LivePeerRecoveryPolicy.classify('RTCPeerConnectionStateFailed'),
        LivePeerRecoveryAction.reconnect,
      );
      expect(
        LivePeerRecoveryPolicy.classify('RTCPeerConnectionStateClosed'),
        LivePeerRecoveryAction.reconnect,
      );
      expect(LivePeerRecoveryPolicy.retryDelay, const Duration(seconds: 6));
    });

    test('leaves checking and new states unchanged', () {
      expect(
        LivePeerRecoveryPolicy.classify('RTCIceConnectionStateChecking'),
        LivePeerRecoveryAction.unchanged,
      );
    });
  });
}
