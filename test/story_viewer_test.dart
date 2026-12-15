import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:benapp/models/memory.dart';
import 'package:benapp/core/events/app_event_bus.dart';
import 'package:benapp/screens/home_screen.dart';
import 'package:benapp/screens/memory_fullscreen_viewer.dart';
import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/memories/data/php_memory_repository.dart';
import 'package:benapp/features/media/data/api_media_repository.dart';
import 'package:benapp/features/social/data/api_social_repository.dart';
import 'package:benapp/features/world/data/api_world_repository.dart';
import 'package:benapp/features/messages/data/api_connect_repository.dart';
import 'package:benapp/features/trust/data/api_trust_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:benapp/services/auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Memory story;
  late ApiClient api;
  late AppEventBus eventBus;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    eventBus = AppEventBus();
    api = ApiClient(
      client: MockClient((_) async => http.Response(
        '{}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      )),
      baseUrl: 'https://api.example.test/api',
    );
    story = Memory(
      id: 'story-test-1',
      ownerId: 2,
      ownerUsername: 'story-user',
      type: MemoryType.text,
      text: 'Story içeriği',
      postType: 'story',
      expiresAt: DateTime.now().add(const Duration(hours: 23)),
      createdAt: DateTime.now(),
    );
  });

  tearDown(() async {
    AuthService.currentUser = null;
    await api.close();
    await eventBus.dispose();
  });

  Future<void> openStory(
    WidgetTester tester, {
    List<Memory>? stories,
    String openUser = 'story-user',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: HomeScreen(
            memories: const [],
            eventBus: eventBus,
            mediaRepository: ApiMediaRepository(api),
            memoryRepository: PhpMemoryRepository(api),
            socialRepository: ApiSocialRepository(api),
            worldRepository: ApiWorldRepository(api),
            connectRepository: ApiConnectRepository(api),
            trustRepository: ApiTrustRepository(api),
            connectionMemories: stories ?? [story],
            currentUser: const BenUser(
              id: 1,
              username: 'reader',
              email: 'reader@example.invalid',
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(openUser));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }


  testWidgets('each Story circle opens the matching account story', (
    tester,
  ) async {
    final now = DateTime.now();
    final olderStory = Memory(
      id: 'story-owner-one',
      ownerId: 2,
      ownerUsername: 'story-user-one',
      type: MemoryType.text,
      text: 'OLDER OWNER STORY CONTENT',
      postType: 'story',
      expiresAt: now.add(const Duration(hours: 20)),
      createdAt: now.subtract(const Duration(hours: 2)),
    );
    final newerStory = Memory(
      id: 'story-owner-two',
      ownerId: 3,
      ownerUsername: 'story-user-two',
      type: MemoryType.text,
      text: 'NEWER OWNER STORY CONTENT',
      postType: 'story',
      expiresAt: now.add(const Duration(hours: 22)),
      createdAt: now.subtract(const Duration(hours: 1)),
    );

    // The newer account is sorted first. Tap the second circle deliberately.
    await openStory(
      tester,
      stories: [olderStory, newerStory],
      openUser: 'story-user-one',
    );

    expect(find.text('OLDER OWNER STORY CONTENT'), findsOneWidget);
    expect(find.text('NEWER OWNER STORY CONTENT'), findsNothing);
  });

  testWidgets('Story opens its memory on a center tap', (tester) async {
    await openStory(tester);
    expect(find.text('STORY • 24 SAAT'), findsOneWidget);

    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(MemoryFullscreenViewer), findsOneWidget);
  });

  testWidgets('Story closes after its six-second progress duration', (tester) async {
    await openStory(tester);
    expect(find.text('STORY • 24 SAAT'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('STORY • 24 SAAT'), findsNothing);
  });

  testWidgets('A vertical swipe dismisses the Story viewer', (tester) async {
    await openStory(tester);
    expect(find.text('STORY • 24 SAAT'), findsOneWidget);

    await tester.dragFrom(const Offset(400, 300), const Offset(0, 220));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('STORY • 24 SAAT'), findsNothing);
  });
}
