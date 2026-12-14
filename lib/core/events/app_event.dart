/// Base contract for transient, in-process BEN application events.
///
/// Events coordinate feature refreshes and lifecycle reactions. They are not a
/// source of truth and must never replace server persistence or authorization.
abstract class AppEvent {
  AppEvent({DateTime? occurredAt})
      : occurredAt = occurredAt ?? DateTime.now();

  final DateTime occurredAt;

  /// Account context for consumers that keep user-specific state.
  ///
  /// A sign-out event remains scoped to the account that just ended.
  int? get accountUserId;
}

/// Why the active identity context changed.
enum SessionChangeReason {
  restored,
  authenticated,
  signedOut,
  noActiveSession,
}

/// Published after BEN has completed a session transition.
final class SessionChanged extends AppEvent {
  SessionChanged({
    required this.previousUserId,
    required this.currentUserId,
    required this.reason,
    super.occurredAt,
  });

  final int? previousUserId;
  final int? currentUserId;
  final SessionChangeReason reason;

  bool get isAuthenticated => currentUserId != null;

  @override
  int? get accountUserId => currentUserId ?? previousUserId;
}
