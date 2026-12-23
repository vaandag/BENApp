import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/memory_menu.dart';

void main() {
  testWidgets('share menu keeps Yazı inside An and Anı and defers live broadcasting', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    MemoryMenuSelection? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () {
                  MemoryMenu.show(
                    context,
                    onSelected: (value) => selected = value,
                  );
                },
                child: const Text('Paylaşım menüsünü aç'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Paylaşım menüsünü aç'));
    await tester.pumpAndSettle();

    expect(find.text('An'), findsOneWidget);
    expect(find.text('Anı'), findsOneWidget);
    expect(find.text('Canlı'), findsNothing);
    expect(find.text('Günlük'), findsNothing);

    await tester.tap(find.text('An'));
    await tester.pumpAndSettle();

    expect(find.text('Yazı'), findsOneWidget);
    expect(find.text('Fotoğraf'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);

    await tester.tap(find.text('Yazı'));
    await tester.pumpAndSettle();

    expect(selected?.action, MemoryAction.text);
    expect(selected?.postType, 'story');
  });
}
