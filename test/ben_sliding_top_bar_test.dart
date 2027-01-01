import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_sliding_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BEN top bar slides its selected state across all destinations',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    var selected = BenSlidingTopBarItem.discover;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: BenSlidingTopBar(
              selectedItem: selected,
              unreadNotificationCount: 4,
              onSelected: (item) => setState(() => selected = item),
            ),
          ),
        ),
      ),
    );

    final discover = find.byKey(
      const ValueKey('ben-topbar-discover'),
    );
    final search = find.byKey(
      const ValueKey('ben-topbar-search'),
    );
    final notifications = find.byKey(
      const ValueKey('ben-topbar-notifications'),
    );

    expect(discover, findsOneWidget);
    expect(find.text('Topluluk'), findsNothing);
    expect(find.text('Keşfet'), findsOneWidget);
    expect(find.textContaining('Takip'), findsOneWidget);
    expect(search, findsOneWidget);
    expect(notifications, findsOneWidget);
    expect(
      tester.getSemantics(discover).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    final following = find.byKey(
      const ValueKey('ben-topbar-following'),
    );
    final discoverTab = find.byKey(
      const ValueKey('ben-topbar-discover'),
    );

    await tester.tap(following);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.following);
    expect(
      tester.getSemantics(following).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    await tester.tap(discoverTab);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.discover);

    await tester.tap(search);
    await tester.pump();
    expect(selected, BenSlidingTopBarItem.discover);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.search);
    expect(
      tester.getSemantics(search).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    await tester.tap(notifications);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.notifications);
    expect(
      tester.getSemantics(notifications).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    final dragStart = tester.getCenter(notifications);
    final dragEnd = tester.getCenter(discover);
    await tester.dragFrom(dragStart, dragEnd - dragStart);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.discover);
    expect(
      tester.getSemantics(discover).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    semanticsHandle.dispose();
  });

  testWidgets('secondary tabs hide feed sections but keep search and notifications',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final selectedItems = <BenSlidingTopBarItem>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BenSlidingTopBar(
            selectedItem: BenSlidingTopBarItem.discover,
            showFeedSections: false,
            unreadNotificationCount: 2,
            onSelected: selectedItems.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Keşfet'), findsNothing);
    expect(find.textContaining('Takip'), findsNothing);
    expect(find.byKey(const ValueKey('ben-topbar-discover')), findsNothing);
    expect(find.byKey(const ValueKey('ben-topbar-following')), findsNothing);
    expect(find.text('Ara'), findsOneWidget);
    expect(find.text('Bildirimler'), findsOneWidget);
    expect(find.byKey(const ValueKey('ben-topbar-search')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ben-topbar-notifications')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('ben-topbar-search')));
    expect(selectedItems, [BenSlidingTopBarItem.search]);

    await tester.tap(find.byKey(const ValueKey('ben-topbar-notifications')));
    expect(selectedItems, [
      BenSlidingTopBarItem.search,
      BenSlidingTopBarItem.notifications,
    ]);
  });

}
