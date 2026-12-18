import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('secondary BEN navigation announces destinations and selection',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BENSecondaryBottomNav(activeIndex: 1),
        ),
      ),
    );

    final mapFinder = find.bySemanticsLabel('Harita');
    final benFinder = find.bySemanticsLabel('BEN');
    final createFinder = find.bySemanticsLabel('Yeni anı oluştur');
    final messagesFinder = find.bySemanticsLabel('Mesajlar');
    final profileFinder = find.bySemanticsLabel('Profil');

    expect(mapFinder, findsOneWidget);
    expect(benFinder, findsOneWidget);
    expect(createFinder, findsOneWidget);
    expect(messagesFinder, findsOneWidget);
    expect(profileFinder, findsOneWidget);

    final mapNode = tester.getSemantics(mapFinder);
    final benNode = tester.getSemantics(benFinder);
    final createNode = tester.getSemantics(createFinder);
    final messagesNode = tester.getSemantics(messagesFinder);

    expect(mapNode.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(mapNode.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(benNode.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(benNode.hasFlag(SemanticsFlag.isSelected), isFalse);
    expect(createNode.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(messagesNode.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(messagesNode.hasFlag(SemanticsFlag.isSelected), isFalse);

    semanticsHandle.dispose();
  });
}
