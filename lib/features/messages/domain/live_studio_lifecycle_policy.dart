import 'package:flutter/widgets.dart';

/// Separates host-lease maintenance from work that only makes sense while
/// the live studio is visible to the user.
abstract final class LiveStudioLifecyclePolicy {
  static bool shouldRunForegroundWork(AppLifecycleState state) =>
      state == AppLifecycleState.resumed;

  /// A host heartbeat is allowed while inactive/hidden/paused where the
  /// operating system permits execution. Detached means the process is
  /// leaving and dispose will stop the live session.
  static bool shouldMaintainHostLease(AppLifecycleState state) =>
      state != AppLifecycleState.detached;
}
