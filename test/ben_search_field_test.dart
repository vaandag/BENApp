import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/core/theme/app_theme.dart';
import 'package:benapp/widgets/ben_search_field.dart';

void main() {
  testWidgets('shared search field preserves input and reports query changes',
      (tester) async {
    final controller = TextEditingController();
    String? changedQuery;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: BenSearchField(
              controller: controller,
              hintText: 'Kişi veya anı ara',
              onChanged: (value) => changedQuery = value,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'istanbul');
    await tester.pump();

    expect(controller.text, 'istanbul');
    expect(changedQuery, 'istanbul');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('shared result segments expose count and selection feedback',
      (tester) async {
    var selectedTab = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Row(
              children: [
                BenSearchSegment(
                  label: 'Kişiler',
                  count: 3,
                  selected: selectedTab == 0,
                  onTap: () => setState(() => selectedTab = 0),
                ),
                BenSearchSegment(
                  label: 'Anılar',
                  count: 8,
                  selected: selectedTab == 1,
                  onTap: () => setState(() => selectedTab = 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Kişiler'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Anılar'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);

    await tester.tap(find.text('Anılar'));
    await tester.pump();

    expect(selectedTab, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
