import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';

void main() {
  setUp(() {
    BENNavigationBridge.select(0);
  });

  testWidgets('shows the five BEN destinations and accessible create action',
      (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);

    int? selectedIndex;
    var createCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BENSecondaryBottomNav(
            activeIndex: 0,
            unreadMessages: 4,
            onSelect: (index) async {
              selectedIndex = index;
            },
            onCreate: () async {
              createCount++;
            },
          ),
        ),
      ),
    );

    expect(find.text('BEN'), findsOneWidget);
    expect(find.text('Harita'), findsOneWidget);
    expect(find.text('Mesajlar'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);
    expect(find.bySemanticsLabel('Yeni anı oluştur'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Mesajlar, 4 okunmamış mesaj'),
      findsOneWidget,
    );

    await tester.tap(
      find.bySemanticsLabel('Mesajlar, 4 okunmamış mesaj'),
    );
    await tester.pump();
    expect(selectedIndex, 3);

    await tester.tap(find.bySemanticsLabel('Yeni anı oluştur'));
    await tester.pump();
    expect(createCount, 1);
  });

  testWidgets('secondary navigation follows the shared selected-tab bridge',
      (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);

    BENNavigationBridge.select(4);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BENSecondaryBottomNav(),
        ),
      ),
    );

    final semantics = tester.getSemantics(
      find.bySemanticsLabel('Profil'),
    );
    expect(semantics.hasFlag(SemanticsFlag.isSelected), isTrue);
  });
}
