import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_mark.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('feed header crops the original BEN app tile cleanly',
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

    final clipFinder = find.byKey(
      const ValueKey('ben-header-logo-clip'),
    );
    final imageFinder = find.byKey(
      const ValueKey('ben-header-logo-image'),
    );
    expect(clipFinder, findsOneWidget);
    expect(imageFinder, findsOneWidget);
    expect(find.bySemanticsLabel('BEN logo'), findsOneWidget);

    expect(tester.getSize(clipFinder).width, BENHeaderLogo.displayWidth);
    expect(tester.getSize(clipFinder).height, BENHeaderLogo.displayHeight);

    final image = tester.widget<Image>(imageFinder);
    expect(image.image, isA<AssetImage>());
    expect((image.image as AssetImage).assetName,
        'assets/branding/benapp_icon_clean.png');
    expect(image.filterQuality, FilterQuality.high);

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
