import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/widgets/ben_app_bar.dart';
import 'package:benapp/widgets/ben_page_scaffold.dart';
import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('production screens do not create raw Flutter AppBars', () {
    final rawAppBar = RegExp(r'\bAppBar\s*\(');
    final violations = <String>[];

    for (final entity in Directory('lib').listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (rawAppBar.hasMatch(source)) {
        violations.add(entity.path);
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Use BENAppBar for standard pages. Full-screen custom headers '
          'must use BEN shared surfaces and design tokens. Violations: ' +
          violations.join(', '),
    );
  });

  testWidgets('BEN page scaffold supplies shared app bar and bottom navigation',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BENPageScaffold(
          appBar: const BENAppBar(
            title: Text('BEN sayfa standardı'),
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BENPageScaffold), findsOneWidget);
    expect(find.byType(BENAppBar), findsOneWidget);
    expect(find.byType(BENSecondaryBottomNav), findsOneWidget);
    expect(find.text('BEN sayfa standardı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
