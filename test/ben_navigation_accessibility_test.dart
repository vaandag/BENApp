import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('secondary BEN navigation announces destinations and selection',
      (tester) async {
    final semantics = SemanticsTester(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BENSecondaryBottomNav(activeIndex: 1),
        ),
      ),
    );

    expect(
      semantics,
      includesNodeWith(
        label: 'Harita',
        flags: <SemanticsFlag>{
          SemanticsFlag.isButton,
          SemanticsFlag.isSelected,
        },
      ),
    );
    expect(
      semantics,
      includesNodeWith(
        label: 'BEN',
        flags: <SemanticsFlag>{SemanticsFlag.isButton},
      ),
    );
    expect(
      semantics,
      includesNodeWith(
        label: 'Yeni anı oluştur',
        flags: <SemanticsFlag>{SemanticsFlag.isButton},
      ),
    );

    semantics.dispose();
  });
}
