import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_mark.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app header displays the transparent approved BEN artwork',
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

    final logoFinder = find.byKey(
      const ValueKey('ben-approved-logo-image'),
    );
    expect(logoFinder, findsOneWidget);
    expect(find.byType(ClipRect), findsNothing);
    expect(find.bySemanticsLabel('BEN logo'), findsOneWidget);

    final image = tester.widget<Image>(logoFinder);
    expect(image.image, isA<AssetImage>());
    expect((image.image as AssetImage).assetName,
        'assets/branding/benapp_header_mark.png');
    expect(image.width, BENHeaderLogo.displayWidth);
    expect(image.height, BENHeaderLogo.displayHeight);
    expect(image.filterQuality, FilterQuality.high);

    semanticsHandle.dispose();
  });

  testWidgets('all BEN marks use the transparent in-app artwork',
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
        'assets/branding/benapp_header_mark.png');
    expect(image.width, 64);
    expect(image.height, 64);
  });
  test('in-app logo has a transparent canvas and preserves the dark eye', () async {
    final asset = await rootBundle.load(BENHeaderLogo.assetPath);
    final codec = await ui.instantiateImageCodec(asset.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    expect(rgba, isNotNull);

    int alphaAt(int x, int y) =>
        rgba!.getUint8((y * image.width + x) * 4 + 3);

    expect(alphaAt(0, 0), 0);
    expect(
      alphaAt(image.width ~/ 2, (image.height * .38).round()),
      greaterThan(200),
    );

    image.dispose();
    codec.dispose();
  });

}
