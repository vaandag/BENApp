import 'package:benapp/features/trust/domain/trust_repository_contract.dart';
import 'package:benapp/services/trust_safety_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ReportRepositoryFake extends Fake
    implements TrustRepositoryContract {
  String? targetType;
  int? targetId;
  String? reason;
  String? details;

  @override
  Future<void> submitReport({
    required String targetType,
    required int targetId,
    required String reason,
    String details = '',
  }) async {
    this.targetType = targetType;
    this.targetId = targetId;
    this.reason = reason;
    this.details = details;
  }
}

void main() {
  testWidgets('live report action submits its live target to Trust',
      (tester) async {
    final repository = _ReportRepositoryFake();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => TrustSafetyActions.report(
                  context,
                  targetType: 'live',
                  targetId: 77,
                  repository: repository,
                ),
                child: const Text('Canlı yayını şikâyet et'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Canlı yayını şikâyet et'));
    await tester.pumpAndSettle();

    expect(find.text('Şikâyet et'), findsOneWidget);
    await tester.tap(find.text('Gönder'));
    await tester.pumpAndSettle();

    expect(repository.targetType, 'live');
    expect(repository.targetId, 77);
    expect(repository.reason, 'other');
    expect(repository.details, '');
    expect(find.text('Şikâyetin alındı. Teşekkür ederiz.'), findsOneWidget);
  });
}
