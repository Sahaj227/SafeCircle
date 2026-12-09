import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/data/models/location_data.dart';
import 'package:safecircle/features/emergency/data/emergency_error.dart';
import 'package:safecircle/features/emergency/data/fake_emergency_repository.dart';
import 'package:safecircle/features/emergency/models/emergency_incident_details.dart';
import 'package:safecircle/features/emergency/services/emergency_controller.dart';
import 'package:safecircle/features/location/services/location_service.dart';

class _FakeLocationService implements LocationService {
  bool shouldThrow = false;

  @override
  Future<LocationData> getCurrentLocation() async {
    if (shouldThrow) {
      throw Exception('GPS disabled');
    }
    return LocationData(
      latitude: 12.9716,
      longitude: 77.5946,
      capturedAt: DateTime.utc(2026, 12, 9, 10, 0),
      accuracyMeters: 5,
    );
  }

  @override
  Stream<LocationData> watchLocation() => Stream.empty();
}

void main() {
  group('EmergencyController', () {
    test('requires explicit location consent before triggering SOS', () async {
      final repo = FakeEmergencyRepository();
      final location = _FakeLocationService();
      final controller = EmergencyController(
        emergencyRepository: repo,
        locationService: location,
        autoEscalationEnabled: false,
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });

      await controller.triggerSos();

      expect(controller.hasActiveIncident, isFalse);
      expect(controller.errorCode, EmergencyFailureCode.consentRequired);
      expect(repo.allIncidents, isEmpty);
    });

    test('reuses the exact same requestId when retrying a failed SOS', () async {
      final repo = FakeEmergencyRepository();
      final location = _FakeLocationService();
      var counter = 0;
      final controller = EmergencyController(
        emergencyRepository: repo,
        locationService: location,
        initialLocationConsent: true,
        autoEscalationEnabled: false,
        requestIdGenerator: () {
          counter += 1;
          return 'req-fixed-$counter';
        },
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });

      repo.nextCreateError = const EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Transient network failure',
      );

      await controller.triggerSos();
      expect(controller.hasActiveIncident, isFalse);
      expect(controller.pendingRequestId, 'req-fixed-1');

      await controller.triggerSos();
      expect(controller.hasActiveIncident, isTrue);
      expect(controller.pendingRequestId, isNull);
      expect(repo.allIncidents, hasLength(1));
      expect(repo.allIncidents.single.requestId, 'req-fixed-1');
    });

    test(
      'distinguishes NOTIFICATION_PENDING from NOTIFIED until confirmed',
      () async {
        final repo = FakeEmergencyRepository(simulatePendingDelivery: true);
        final controller = EmergencyController(
          emergencyRepository: repo,
          locationService: _FakeLocationService(),
          initialLocationConsent: true,
          autoEscalationEnabled: false,
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });

        await controller.triggerSos();
        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.notificationPending,
        );

        repo.confirmNotificationDelivery(controller.activeIncident!.incident.id);
        await Future<void>.delayed(Duration.zero);

        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.notified,
        );
      },
    );

    test(
      'escalates, resolves, and closes an incident through the full lifecycle',
      () async {
        final repo = FakeEmergencyRepository();
        final controller = EmergencyController(
          emergencyRepository: repo,
          locationService: _FakeLocationService(),
          initialLocationConsent: true,
          autoEscalationEnabled: false,
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });

        await controller.triggerSos();
        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.notified,
        );

        await controller.triggerEscalation(reason: 'Manual escalation');
        expect(controller.activeIncident?.escalationLevel, 1);
        expect(
          controller.activeIncident?.assignedResponderIds,
          containsAll(['responder-1', 'responder-2']),
        );

        await repo.acknowledgeIncidentAs(
          incidentId: controller.activeIncident!.incident.id,
          responderId: 'responder-1',
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.acknowledged,
        );

        await controller.resolveIncident();
        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.resolved,
        );

        await controller.closeIncident(closureReason: 'Arrived home safely');
        expect(
          controller.activeIncident?.lifecycleState,
          EmergencyLifecycleState.closed,
        );
        expect(
          controller.activeIncident?.closureReason,
          'Arrived home safely',
        );
      },
    );
  });
}
