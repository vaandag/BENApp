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
  int markReadCalls = 0;
  List<Map<String, dynamic>> notifications = <Map<String, dynamic>>[];

  @override
  Future<List<Map<String, dynamic>>> listNotifications({int? userId}) async {
    listCalls++;
    return notifications;
  }

  @override
  Future<int> unreadNotificationCount() async {
    unreadCalls++;
    return notifications.where((item) =>
        item['is_read'] == 0 || item['is_read'] == '0' || item['is_read'] == false
    ).length;
  }

  @override
  Future<void> markNotificationRead(int notificationId) async {
    markReadCalls++;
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

    expect(repository.listCalls, 1);
    expect(repository.unreadCalls, 1);
    expect(repository.feedCalls, 0);

    lifecycleObserver.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();

    expect(repository.feedCalls, 0);

    lifecycleObserver.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(repository.feedCalls, 1);

    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(repository.feedCalls, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    AuthService.currentUser = null;
  });
  testWidgets('tapping a reply notification marks it read and forwards its full destination',
      (tester) async {
    AuthService.currentUser = const BenUser(
      id: 72,
      username: 'notification_test',
      email: 'notification@example.test',
    );
    final repository = _NotificationsRepositoryFake()
      ..notifications = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 501,
          'type': 'comment_reply',
          'text': '@deniz yorumuna yanıt verdi.',
          'is_read': 0,
          'created_at': '2026-12-13 12:00:00',
          'target_type': 'memory',
          'target_id': 801,
          'actor_user_id': 44,
          'target_comment_id': 9901,
        },
      ];
    Map<String, dynamic>? openedNotification;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => NotificationsScreen(
                        repository: repository,
                        onOpenNotification: (notification) async {
                          openedNotification = notification;
                        },
                      ),
                    ),
                  );
                },
                child: const Text('Bildirimleri aç'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Bildirimleri aç'));
    await tester.pumpAndSettle();
    expect(find.text('@deniz yorumuna yanıt verdi.'), findsOneWidget);

    await tester.tap(find.text('@deniz yorumuna yanıt verdi.'));
    await tester.pumpAndSettle();

    expect(repository.markReadCalls, 1);
    expect(openedNotification?['target_type'], 'memory');
    expect(openedNotification?['target_id'], 801);
    expect(openedNotification?['target_comment_id'], 9901);
    expect(openedNotification?['actor_user_id'], 44);

    await tester.pumpWidget(const SizedBox.shrink());
    AuthService.currentUser = null;
  });

}
