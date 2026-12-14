import 'package:benapp/widgets/ben_text_card_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the author line and full BEN logo plaque', (tester) async {
    tester.view.physicalSize = const Size(420, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: BENTextCardFrame(
                backgroundColor: const Color(0xFFF8F8F6),
                authorLabel: 'bican.e',
                constraints: const BoxConstraints(minHeight: 260),
                child: const Text('Hayat durur garip garip gel.'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('bican.e:'), findsOneWidget);
    expect(find.text('Hayat durur garip garip gel.'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                BENTextCardFrame.logoAsset,
      ),
      findsOneWidget,
    );
  });
}
