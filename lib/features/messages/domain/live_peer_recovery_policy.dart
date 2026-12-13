/// Recovery behavior for transient WebRTC peer connection states.
enum LivePeerRecoveryAction {
  connected,
  waitForRecovery,
  reconnect,
  unchanged,
}

abstract final class LivePeerRecoveryPolicy {
  static const Duration disconnectGracePeriod = Duration(seconds: 8);
  static const Duration retryDelay = Duration(seconds: 6);

  static LivePeerRecoveryAction classify(Object state) {
    final value = state.toString().toLowerCase();
    if (value.contains('failed') || value.contains('closed')) {
      return LivePeerRecoveryAction.reconnect;
    }
    // "disconnected" also contains the substring "connected", so it must
    // be checked first.
    if (value.contains('disconnected')) {
      return LivePeerRecoveryAction.waitForRecovery;
    }
    if (value.contains('connected') || value.contains('completed')) {
      return LivePeerRecoveryAction.connected;
    }
    return LivePeerRecoveryAction.unchanged;
  }
}
