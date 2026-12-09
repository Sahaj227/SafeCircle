import 'dart:async';

import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';
import '../../../data/models/responder.dart';
import '../../emergency/data/emergency_error.dart';
import '../../emergency/models/emergency_incident_details.dart';
import '../models/responder_incident_summary.dart';
import 'responder_repository.dart';

class FakeResponderRepository implements ResponderRepository {
  FakeResponderRepository({
    String userId = 'responder-1',
    ResponderVerificationStatus verificationStatus =
        ResponderVerificationStatus.verified,
    bool optedIn = true,
    bool isAvailable = true,
    String displayName = 'Verified Responder',
    List<ResponderAssignment>? initialAssignments,
  }) : _profile = ResponderProfile(
         responder: Responder(userId: userId, isAvailable: isAvailable),
         verificationStatus: verificationStatus,
         optedIn: optedIn,
         displayName: displayName,
       ),
       _assignments = List<ResponderAssignment>.from(
         initialAssignments ?? const [],
       );

  ResponderProfile _profile;
  final List<ResponderAssignment> _assignments;
  EmergencyFailure? nextActionError;

  final _profileController = StreamController<ResponderProfile>.broadcast();
  final _assignmentsController =
      StreamController<List<ResponderAssignment>>.broadcast();

  static List<ResponderAssignment> sampleAssignments() {
    final now = DateTime.now().toUtc();
    return [
      ResponderAssignment(
        incident: Incident(
          id: 'inc-sample-1',
          userId: 'user-101',
          status: IncidentStatus.open,
          location: LocationData(
            latitude: 12.9716,
            longitude: 77.5946,
            capturedAt: now,
            accuracyMeters: 12,
          ),
          createdAt: now,
        ),
        lifecycleState: EmergencyLifecycleState.notified,
        escalationLevel: 0,
        distanceMeters: 420,
      ),
    ];
  }

  @override
  Future<ResponderProfile> getResponderProfile() async => _profile;

  @override
  Stream<ResponderProfile> watchResponderProfile() async* {
    yield _profile;
    yield* _profileController.stream;
  }

  @override
  Future<ResponderProfile> setOptIn({required bool optedIn}) async {
    _profile = _profile.copyWith(
      optedIn: optedIn,
      responder: Responder(
        userId: _profile.responder.userId,
        isAvailable: optedIn ? _profile.responder.isAvailable : false,
      ),
    );
    _profileController.add(_profile);
    _emitAssignments();
    return _profile;
  }

  @override
  Future<ResponderProfile> setAvailability({required bool isAvailable}) async {
    if (isAvailable && !_profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Responder must be opted in and verified before enabling availability.',
      );
    }
    _profile = _profile.copyWith(
      responder: Responder(
        userId: _profile.responder.userId,
        isAvailable: isAvailable,
      ),
    );
    _profileController.add(_profile);
    return _profile;
  }

  void setVerificationStatus(ResponderVerificationStatus status) {
    _profile = _profile.copyWith(
      verificationStatus: status,
      responder: Responder(
        userId: _profile.responder.userId,
        isAvailable: status == ResponderVerificationStatus.verified
            ? _profile.responder.isAvailable
            : false,
      ),
    );
    _profileController.add(_profile);
    _emitAssignments();
  }

  void seedAssignments(List<ResponderAssignment> items) {
    _assignments
      ..clear()
      ..addAll(items);
    _emitAssignments();
  }

  @override
  Stream<List<ResponderAssignment>> watchAssignedIncidents() async* {
    yield _visibleAssignments();
    yield* _assignmentsController.stream;
  }

  @override
  Future<void> acknowledgeIncident(String incidentId) async {
    if (nextActionError != null) {
      final err = nextActionError!;
      nextActionError = null;
      throw err;
    }
    if (!_profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Only opted-in verified responders may acknowledge incidents.',
      );
    }

    final index = _assignments.indexWhere((a) => a.incident.id == incidentId);
    if (index == -1) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Responder is not assigned to this incident.',
      );
    }

    final current = _assignments[index];
    if (current.lifecycleState == EmergencyLifecycleState.acknowledged) {
      if (current.incident.acknowledgedBy == _profile.responder.userId) {
        return;
      }
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident already acknowledged by another responder.',
      );
    }

    if (!current.canAcknowledge) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident cannot be acknowledged in its current state.',
      );
    }

    _assignments[index] = ResponderAssignment(
      incident: Incident(
        id: current.incident.id,
        userId: current.incident.userId,
        status: IncidentStatus.acknowledged,
        location: current.incident.location,
        createdAt: current.incident.createdAt,
        acknowledgedBy: _profile.responder.userId,
      ),
      lifecycleState: EmergencyLifecycleState.acknowledged,
      escalationLevel: current.escalationLevel,
      distanceMeters: current.distanceMeters,
    );
    _emitAssignments();
  }

  @override
  Future<void> resolveIncident(String incidentId) async {
    if (nextActionError != null) {
      final err = nextActionError!;
      nextActionError = null;
      throw err;
    }
    if (!_profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Only opted-in verified responders may resolve incidents.',
      );
    }

    final index = _assignments.indexWhere((a) => a.incident.id == incidentId);
    if (index == -1) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Responder is not assigned to this incident.',
      );
    }

    final current = _assignments[index];
    if (current.lifecycleState == EmergencyLifecycleState.resolved) {
      return;
    }
    if (!current.canResolve) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident cannot be resolved in its current state.',
      );
    }

    _assignments[index] = ResponderAssignment(
      incident: Incident(
        id: current.incident.id,
        userId: current.incident.userId,
        status: IncidentStatus.resolved,
        location: current.incident.location,
        createdAt: current.incident.createdAt,
        acknowledgedBy: current.incident.acknowledgedBy,
      ),
      lifecycleState: EmergencyLifecycleState.resolved,
      escalationLevel: current.escalationLevel,
      distanceMeters: current.distanceMeters,
    );
    _emitAssignments();
  }

  List<ResponderAssignment> _visibleAssignments() {
    if (!_profile.canGoAvailable) {
      return const [];
    }
    return List<ResponderAssignment>.unmodifiable(_assignments);
  }

  void _emitAssignments() {
    _assignmentsController.add(_visibleAssignments());
  }

  void dispose() {
    _profileController.close();
    _assignmentsController.close();
  }
}
