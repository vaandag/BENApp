import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/features/memories/domain/memory_repository_contract.dart';
import 'package:benapp/models/memory.dart';
import 'package:benapp/screens/edit_memory_screen.dart';
import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';
import 'package:benapp/widgets/ben_app_bar.dart';
import 'package:benapp/widgets/ben_page_scaffold.dart';

class _UnusedMemoryRepository implements MemoryRepositoryContract {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('edit memory uses the BEN glass header and a single save action',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final memory = Memory.text(
      text: 'Test memory body',
      title: 'Test memory',
    ).copyWith(id: '123', ownerId: 7);

    await tester.pumpWidget(
      MaterialApp(
        home: EditMemoryScreen(
          memory: memory,
          memoryRepository: _UnusedMemoryRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BENPageScaffold), findsOneWidget);
    expect(find.byType(BENAppBar), findsOneWidget);
    expect(find.text('Anıyı düzenle'), findsOneWidget);
    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.text('Değişiklikleri kaydet'), findsNothing);
    expect(find.byType(BENSecondaryBottomNav), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
