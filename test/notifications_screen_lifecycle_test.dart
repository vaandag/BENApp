import 'package:benapp/core/paging/cursor_page.dart';
import 'package:benapp/features/identity/domain/ben_user.dart';
import 'package:benapp/features/messages/domain/connect_repository_contract.dart';
import 'package:benapp/features/messages/domain/notification_feed.dart';
import 'package:benapp/screens/notifications_screen.dart';
import 'package:benapp/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _NotificationsRepositoryFake extends Fake
    implements ConnectRepositoryContract {
  int listCalls = 0;
  int unreadCalls = 0;
  int feedCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> listNotifications({int? userId}) async {
    listCalls++;
    return const <Map<String, dynamic>>[];
  }

  @override
  Future<int> unreadNotificationCount() async {
    unreadCalls++;
    return 0;
  }

  @override
  Future<NotificationFeed> fetchNotificationFeed({
    int afterId = 0,
    int limit = 50,
  }) async {
    feedCalls++;
    return NotificationFeed(
      page: CursorPage<Map<String, dynamic>>(
        items: const <Map<String, dynamic>>[],
        nextCursor: afterId,
        hasMore: false,
      ),
      unreadCount: 0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('notification feed pauses in background and refreshes on resume',
      (tester) async {
    AuthService.currentUser = const BenUser(
      id: 71,
      username: 'lifecycle_test',
      email: 'lifecycle@example.test',
    );
    final repository = _NotificationsRepositoryFake();

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsScreen(repository: repository),
      ),
    );
    await tester.pumpAndSettle();

    final screenState = tester.state(find.byType(NotificationsScreen));
    final lifecycleObserver = screenState as WidgetsBindingObserver;

    expect((screenState as dynamic).isRefreshingForTesting, isFalse);
    expect((screenState as dynamic).hasLoadedForTesting, isTrue);
    expect(repository.listCalls, 1);
    expect(repository.unreadCalls, 1);
    expect(repository.feedCalls, 0);

    lifecycleObserver.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect((screenState as dynamic).isForegroundForTesting, isFalse);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();

    expect(repository.feedCalls, 0);

    lifecycleObserver.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect((screenState as dynamic).isForegroundForTesting, isTrue);
    expect((screenState as dynamic).isRefreshingForTesting, isTrue);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(repository.feedCalls, 1);

    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(repository.feedCalls, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    AuthService.currentUser = null;
  });
}
