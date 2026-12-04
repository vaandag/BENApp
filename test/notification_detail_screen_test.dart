import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/screens/notification_detail_screen.dart';

void main() {
  testWidgets('announcement notification opens as a full page, not a popup',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NotificationDetailScreen(
          notification: {
            'type': 'announcement',
            'text': 'BEN yenilikleri\nYeni özellikler yayında.',
            'created_at': '2026-12-02 20:00:00',
          },
        ),
      ),
    );

    expect(find.text('BEN yenilikleri'), findsOneWidget);
    expect(find.text('Yeni özellikler yayında.'), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
