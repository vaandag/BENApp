import 'dart:async';

import 'app_event.dart';

/// In-process event channel shared by the application's feature modules.
///
/// The bus is intentionally small: repositories remain the source of truth,
/// while events tell other modules when they should refresh or discard
/// account-scoped state. Events are transient and are never persisted.
final class AppEventBus {
  final StreamController<AppEvent> _controller =
      StreamController<AppEvent>.broadcast();

  bool _disposed = false;
  SessionChanged? _latestSession;

  Stream<AppEvent> get stream => _controller.stream;

  /// Listen only to one event type without importing another feature's UI.
  Stream<T> on<T extends AppEvent>() =>
      _controller.stream.where((event) => event is T).cast<T>();

  /// A replaying view of the latest session state plus future transitions.
  ///
  /// Feature modules often subscribe after bootstrap has restored the session.
  /// Replaying this state prevents those modules from missing the initial
  /// account context.
  Stream<SessionChanged> watchSession() =>
      Stream<SessionChanged>.multi((controller) {
        final latest = _latestSession;
        if (latest != null) controller.add(latest);

        final subscription = on<SessionChanged>().listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = subscription.cancel;
      });

  /// Listen only to events associated with a particular account.
  ///
  /// This includes sign-out events because those retain the previous account
  /// ID, allowing consumers to clear that account's in-memory state.
  Stream<AppEvent> forAccount(int userId) =>
      _controller.stream.where((event) => event.accountUserId == userId);

  void publish(AppEvent event) {
    if (_disposed) {
      throw StateError('BEN AppEventBus has already been disposed.');
    }
    if (event is SessionChanged) _latestSession = event;
    _controller.add(event);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.close();
  }
}
