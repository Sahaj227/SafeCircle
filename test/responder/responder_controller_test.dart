import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/features/emergency/data/emergency_error.dart';
import 'package:safecircle/features/emergency/models/emergency_incident_details.dart';
import 'package:safecircle/features/responder/data/fake_responder_repository.dart';
import 'package:safecircle/features/responder/models/responder_incident_summary.dart';
import 'package:safecircle/features/responder/services/responder_controller.dart';

void main() {
  group('ResponderController', () {
    test(
      'blocks unverified responders from enabling availability or seeing incidents',
      () async {
        final repo = FakeResponderRepository(
          verificationStatus: ResponderVerificationStatus.unverified,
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
        expect(controller.profile?.isVerified, isFalse);
        expect(controller.assignments, isEmpty);

        await controller.toggleAvailability(true);
        expect(controller.profile?.responder.isAvailable, isFalse);
        expect(controller.errorMessage, isNotNull);
      },
    );

    test(
      'allows verified opted-in responder to toggle availability, acknowledge, and resolve',
      () async {
        final repo = FakeResponderRepository(
          verificationStatus: ResponderVerificationStatus.verified,
          optedIn: true,
          isAvailable: false,
          initialAssignments: FakeResponderRepository.sampleAssignments(),
        );
        final controller = ResponderController(repository: repo);
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });

        await controller.initialize();
        expect(controller.assignments, hasLength(1));

        await controller.toggleAvailability(true);
        expect(controller.profile?.responder.isAvailable, isTrue);

        final acked = await controller.acknowledgeIncident('inc-sample-1');
        await Future<void>.delayed(Duration.zero);
        expect(acked, isTrue);
        expect(
          controller.findAssignment('inc-sample-1')?.lifecycleState,
          EmergencyLifecycleState.acknowledged,
        );

        final resolved = await controller.resolveIncident('inc-sample-1');
        await Future<void>.delayed(Duration.zero);
        expect(resolved, isTrue);
        expect(
          controller.findAssignment('inc-sample-1')?.lifecycleState,
          EmergencyLifecycleState.resolved,
        );
      },
    );

    test('surfaces errors cleanly when acknowledgement fails', () async {
      final repo = FakeResponderRepository(
        initialAssignments: FakeResponderRepository.sampleAssignments(),
      );
      repo.nextActionError = const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Responder is not assigned to this incident.',
      );
      final controller = ResponderController(repository: repo);
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });

      await controller.initialize();
      final ok = await controller.acknowledgeIncident('inc-sample-1');

      expect(ok, isFalse);
      expect(
        controller.errorMessage,
        'Responder is not assigned to this incident.',
      );
    });
  });
}
