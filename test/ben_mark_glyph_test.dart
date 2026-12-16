import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_mark.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('feed header crops the original BEN app logo without its tile',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: BENHeaderLogo()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final painterFinder = find.byKey(
      const ValueKey('ben-header-logo-crop'),
    );
    expect(painterFinder, findsOneWidget);
    expect(find.bySemanticsLabel('BEN logo'), findsOneWidget);
    final renderObject = tester.renderObject<RenderCustomPaint>(painterFinder);
    expect(renderObject.painter, isA<CustomPainter>());
    expect(renderObject.size.width, BENHeaderLogo.displayWidth);
    expect(renderObject.size.height, BENHeaderLogo.displayHeight);

    semanticsHandle.dispose();
  });

  testWidgets('original launcher image remains available separately',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: BENMark(size: 64, glow: false)),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<AssetImage>());
    expect((image.image as AssetImage).assetName,
        'assets/branding/benapp_icon_clean.png');
  });
}
