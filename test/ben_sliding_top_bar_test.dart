import 'dart:ui' show SemanticsFlag;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/widgets/ben_sliding_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BEN top bar slides across discover, following and search',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    var selected = BenSlidingTopBarItem.discover;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: BenSlidingTopBar(
              selectedItem: selected,
              onSelected: (item) => setState(() => selected = item),
            ),
          ),
        ),
      ),
    );
    final discover = find.byKey(const ValueKey('ben-topbar-discover'));
    final following = find.byKey(const ValueKey('ben-topbar-following'));
    final search = find.byKey(const ValueKey('ben-topbar-search'));
    expect(discover, findsOneWidget);
    expect(following, findsOneWidget);
    expect(search, findsOneWidget);
    expect(find.text('Bildirimler'), findsNothing);
    expect(tester.getSemantics(discover).hasFlag(SemanticsFlag.isSelected), isTrue);

    await tester.tap(following);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.following);
    await tester.tap(discover);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.discover);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.search);
    expect(tester.getSemantics(search).hasFlag(SemanticsFlag.isSelected), isTrue);

    await tester.dragFrom(
      tester.getCenter(search),
      tester.getCenter(discover) - tester.getCenter(search),
    );
    await tester.pumpAndSettle();
    expect(selected, BenSlidingTopBarItem.discover);
    semanticsHandle.dispose();
  });
}
