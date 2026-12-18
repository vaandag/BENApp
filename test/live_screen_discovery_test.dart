import 'package:benapp/features/economy/domain/economy_repository_contract.dart';
import 'package:benapp/features/messages/domain/connect_repository_contract.dart';
import 'package:benapp/features/trust/domain/trust_repository_contract.dart';
import 'package:benapp/screens/live_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeConnectRepository implements ConnectRepositoryContract {
  int liveListCalls = 0;
  List<Map<String, dynamic>> sessions = const [];

  @override
  Future<List<Map<String, dynamic>>> listLiveSessions() async {
    liveListCalls++;
    return sessions;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEconomyRepository implements EconomyRepositoryContract {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTrustRepository implements TrustRepositoryContract {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live discovery refreshes in foreground and pauses in background',
      (tester) async {
    final connect = _FakeConnectRepository()
      ..sessions = [
        {
          'id': 12,
          'title': 'BEN CANLI',
          'username': 'ben_test',
          'viewers': 3,
        },
      ];

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveScreen(
          connect: connect,
          economy: _FakeEconomyRepository(),
          trustRepository: _FakeTrustRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(connect.liveListCalls, 1);
    expect(find.text('BEN CANLI'), findsOneWidget);

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(connect.liveListCalls, 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(seconds: 40));
    expect(connect.liveListCalls, 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(connect.liveListCalls, 3);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
