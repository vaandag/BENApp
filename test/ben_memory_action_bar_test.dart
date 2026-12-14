import 'package:benapp/widgets/ben_memory_action_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('memory actions share consistent labels and callbacks', (tester) async {
    var likes = 0;
    var comments = 0;
    var pins = 0;
    var shares = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: BENMemoryActionBar(
              liked: false,
              pinned: false,
              likeCount: 12,
              commentCount: 3,
              onLike: () => likes++,
              onComment: () => comments++,
              onPin: () => pins++,
              onShare: () => shares++,
              onMap: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Beğen 12'), findsOneWidget);
    expect(find.text('Yorum 3'), findsOneWidget);
    expect(find.text('Sabitle'), findsOneWidget);
    expect(find.text('Paylaş'), findsOneWidget);
    expect(find.byTooltip('Haritada göster'), findsOneWidget);

    await tester.tap(find.byTooltip('Beğen'));
    await tester.tap(find.byTooltip('Yorum'));
    await tester.tap(find.byTooltip('Sabitle'));
    await tester.tap(find.byTooltip('Paylaş'));

    expect(likes, 1);
    expect(comments, 1);
    expect(pins, 1);
    expect(shares, 1);
  });
}
