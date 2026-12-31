import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_sliding_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shared BEN top bar fits compact phone widths without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BenSlidingTopBar(
            selectedItem: BenSlidingTopBarItem.discover,
            unreadNotificationCount: 123,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Topluluk'), findsNothing);
    expect(find.text('Keşfet'), findsOneWidget);
    expect(find.textContaining('Takip'), findsOneWidget);
    
    expect(find.text('Ara'), findsOneWidget);
    expect(find.text('Bildirimler'), findsOneWidget);
  });
}
