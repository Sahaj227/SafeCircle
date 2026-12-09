import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/features/responder/data/fake_responder_repository.dart';
import 'package:safecircle/features/responder/models/responder_incident_summary.dart';
import 'package:safecircle/features/responder/screens/responder_dashboard_screen.dart';
import 'package:safecircle/features/responder/services/responder_controller.dart';

void main() {
  testWidgets('Responder dashboard hides incidents when unverified', (
    tester,
  ) async {
    final repo = FakeResponderRepository(
      verificationStatus: ResponderVerificationStatus.pendingApproval,
      optedIn: false,
      isAvailable: false,
      initialAssignments: FakeResponderRepository.sampleAssignments(),
    );
    final controller = ResponderController(repository: repo);
    addTearDown(() {
      controller.dispose();
      repo.dispose();
    });
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(home: ResponderDashboardScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending Approval'), findsOneWidget);
    expect(
      find.text(
        'Assigned incidents are hidden until you are verified and opted in.',
      ),
      findsOneWidget,
    );
    expect(find.text('Incident inc-sample-1'), findsNothing);
  });

  testWidgets(
    'Verified responder can open assigned incident and acknowledge/resolve',
    (tester) async {
      final repo = FakeResponderRepository(
        initialAssignments: FakeResponderRepository.sampleAssignments(),
      );
      final controller = ResponderController(repository: repo);
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });
      await controller.initialize();

      await tester.pumpWidget(
        MaterialApp(home: ResponderDashboardScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verified'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assigned-incident-inc-sample-1')));
      await tester.pumpAndSettle();

      expect(find.text('Authorized Incident Location'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('responder-acknowledge-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Status: ACKNOWLEDGED'), findsOneWidget);

      await tester.tap(find.byKey(const Key('responder-resolve-button')));
      await tester.pumpAndSettle();
      expect(find.text('Status: RESOLVED'), findsOneWidget);
    },
  );
}
