import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_mark.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BEN header mark is drawn with a scalable painter, not an image',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: BENMarkGlyph(size: 48, glow: true),
          ),
        ),
      ),
    );

    final painterFinder = find.byKey(
      const ValueKey('ben-original-mark-painter'),
    );
    expect(painterFinder, findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.bySemanticsLabel('BEN logo'), findsOneWidget);

    final renderObject = tester.renderObject<RenderCustomPaint>(painterFinder);
    expect(renderObject.painter, isNotNull);
    expect(renderObject.size.width, 48);
    expect(renderObject.size.height, 48);

    semanticsHandle.dispose();
  });

  testWidgets('BEN logo painter scales cleanly for larger brand placements',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: BENMarkGlyph(size: 72, glow: false),
          ),
        ),
      ),
    );

    final renderObject = tester.renderObject<RenderCustomPaint>(
      find.byKey(const ValueKey('ben-original-mark-painter')),
    );
    expect(renderObject.size.width, 72);
    expect(renderObject.size.height, 72);
  });
}
