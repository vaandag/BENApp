import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_sliding_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BEN top bar slides its selected state across all destinations',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    var selected = BenSlidingTopBarItem.community;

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

    final community = find.byKey(
      const ValueKey('ben-topbar-community'),
    );
    final search = find.byKey(
      const ValueKey('ben-topbar-search'),
    );
    final notifications = find.byKey(
      const ValueKey('ben-topbar-notifications'),
    );

    expect(community, findsOneWidget);
    expect(search, findsOneWidget);
    expect(notifications, findsOneWidget);
    expect(
      tester.getSemantics(community).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    final following = find.byKey(
      const ValueKey('ben-topbar-following'),
    );
    final forYou = find.byKey(
      const ValueKey('ben-topbar-forYou'),
    );

    await tester.tap(following);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.following);
    expect(
      tester.getSemantics(following).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    await tester.tap(forYou);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.forYou);

    await tester.tap(search);
    await tester.pump();
    expect(selected, BenSlidingTopBarItem.forYou);
    await tester.pump(const Duration(milliseconds: 300));
    expect(selected, BenSlidingTopBarItem.search);
    expect(
      tester.getSemantics(search).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    await tester.tap(notifications);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(selected, BenSlidingTopBarItem.notifications);
    expect(
      tester.getSemantics(notifications).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    final dragStart = tester.getCenter(community);
    final dragEnd = tester.getCenter(notifications);
    await tester.dragFrom(dragStart, dragEnd - dragStart);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.notifications);
    expect(
      tester.getSemantics(notifications).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );

    semanticsHandle.dispose();
  });
}
