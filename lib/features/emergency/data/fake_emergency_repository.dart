import 'dart:async';

import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';
import '../models/emergency_incident_details.dart';
import 'emergency_error.dart';
import 'emergency_lifecycle_repository.dart';

/// In-memory fake for local development and feature testing without Firebase.
class FakeEmergencyRepository implements EmergencyLifecycleRepository {
  FakeEmergencyRepository({
    this.currentUserId = 'demo-user-1',
    this.initialResponderIds = const ['responder-1'],
    this.escalationResponderIds = const ['responder-2'],
    this.emergencyContactIds = const ['contact-1'],
    this.simulatePendingDelivery = false,
  });

  final String currentUserId;
  final List<String> initialResponderIds;
  final List<String> escalationResponderIds;
  final List<String> emergencyContactIds;
  bool simulatePendingDelivery;
  EmergencyFailure? nextCreateError;

  final Map<String, EmergencyIncidentDetails> _incidents = {};
  final Map<String, String> _requestIdToIncidentId = {};
  final Map<String, StreamController<EmergencyIncidentDetails>> _controllers =
      {};
  int _incidentCounter = 0;
  int _eventCounter = 0;

  List<EmergencyIncidentDetails> get allIncidents =>
      _incidents.values.toList(growable: false);

  @override
  Future<Incident> createIncident({
    required String requestId,
    required LocationData location,
  }) async {
    if (nextCreateError != null) {
      final err = nextCreateError!;
      nextCreateError = null;
      throw err;
    }

    final key = '$currentUserId::$requestId';
    final existingId = _requestIdToIncidentId[key];
    if (existingId != null && _incidents.containsKey(existingId)) {
      return _incidents[existingId]!.incident;
    }

    _incidentCounter += 1;
    final incidentId = 'inc-$_incidentCounter';
    final now = DateTime.now().toUtc();

    final events = <EmergencyTimelineEvent>[
      _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.created,
        actorUserId: currentUserId,
        createdAt: now,
      ),
      _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.notificationPending,
        actorUserId: currentUserId,
        createdAt: now,
      ),
    ];

    final recipients = <String>{
      ...initialResponderIds,
      ...emergencyContactIds,
    }.toList(growable: false);

    final confirmed = !simulatePendingDelivery && recipients.isNotEmpty;
    if (confirmed) {
      events.add(
        _newEvent(
          incidentId: incidentId,
          type: EmergencyTimelineEventType.notified,
          actorUserId: currentUserId,
          createdAt: now,
          metadata: {'deliveredRecipientIds': recipients},
        ),
      );
    }

    final lifecycle = confirmed
        ? EmergencyLifecycleState.notified
        : EmergencyLifecycleState.notificationPending;

    final incident = Incident(
      id: incidentId,
      userId: currentUserId,
      status: lifecycle.toSharedStatus(),
      location: location,
      createdAt: now,
    );

    final details = EmergencyIncidentDetails(
      incident: incident,
      requestId: requestId,
      lifecycleState: lifecycle,
      assignedResponderIds: List<String>.unmodifiable(initialResponderIds),
      notifiedRecipientIds: confirmed
          ? List<String>.unmodifiable(recipients)
          : const [],
      escalationLevel: 0,
      updatedAt: now,
      events: List<EmergencyTimelineEvent>.unmodifiable(events),
    );

    _incidents[incidentId] = details;
    _requestIdToIncidentId[key] = incidentId;
    _emit(details);
    return incident;
  }

  /// Simulates backend notification confirmation for an async pending dispatch.
  void confirmNotificationDelivery(String incidentId) {
    final current = _requireIncident(incidentId);
    if (current.lifecycleState != EmergencyLifecycleState.notificationPending) {
      return;
    }
    final now = DateTime.now().toUtc();
    final recipients = <String>{
      ...current.assignedResponderIds,
      ...emergencyContactIds,
    }.toList(growable: false);

    final updated = _updateIncident(
      current,
      lifecycleState: EmergencyLifecycleState.notified,
      notifiedRecipientIds: recipients,
      updatedAt: now,
      newEvent: _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.notified,
        actorUserId: 'notification-service',
        createdAt: now,
      ),
    );
    _emit(updated);
  }

  @override
  Future<EmergencyIncidentDetails> getIncidentDetails(String incidentId) async {
    return _requireIncident(incidentId);
  }

  @override
  Stream<Incident> watchIncident(String incidentId) {
    return watchIncidentDetails(incidentId).map((details) => details.incident);
  }

  @override
  Stream<EmergencyIncidentDetails> watchIncidentDetails(
    String incidentId,
  ) async* {
    yield _requireIncident(incidentId);
    yield* _controllerFor(incidentId).stream;
  }

  @override
  Future<EmergencyIncidentDetails> triggerEscalation(
    String incidentId, {
    String? reason,
  }) async {
    final current = _requireIncident(incidentId);
    if (!current.lifecycleState.isEscalatable) {
      throw EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Cannot escalate incident in state ${current.lifecycleState.name}.',
      );
    }

    final now = DateTime.now().toUtc();
    final nextLevel = current.escalationLevel + 1;
    final mergedResponders = <String>{
      ...current.assignedResponderIds,
      ...escalationResponderIds,
    }.toList(growable: false);
    final recipients = <String>{
      ...mergedResponders,
      ...emergencyContactIds,
    }.toList(growable: false);

    final nextState = simulatePendingDelivery
        ? current.lifecycleState
        : EmergencyLifecycleState.notified;

    final events = <EmergencyTimelineEvent>[
      ...current.events,
      _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.escalated,
        actorUserId: currentUserId,
        createdAt: now,
        metadata: {
          'escalationLevel': nextLevel,
          'reason': ?reason,
        },
      ),
      if (!simulatePendingDelivery)
        _newEvent(
          incidentId: incidentId,
          type: EmergencyTimelineEventType.notified,
          actorUserId: currentUserId,
          createdAt: now,
        ),
    ];

    final updated = current.copyWith(
      incident: Incident(
        id: current.incident.id,
        userId: current.incident.userId,
        status: nextState.toSharedStatus(),
        location: current.incident.location,
        createdAt: current.incident.createdAt,
        acknowledgedBy: current.incident.acknowledgedBy,
      ),
      lifecycleState: nextState,
      assignedResponderIds: mergedResponders,
      notifiedRecipientIds: simulatePendingDelivery
          ? current.notifiedRecipientIds
          : recipients,
      escalationLevel: nextLevel,
      lastEscalatedAt: now,
      updatedAt: now,
      events: List<EmergencyTimelineEvent>.unmodifiable(events),
    );

    _incidents[incidentId] = updated;
    _emit(updated);
    return updated;
  }

  /// Helper used by responder fakes/tests to specify which responder is acting.
  Future<void> acknowledgeIncidentAs({
    required String incidentId,
    required String responderId,
  }) async {
    final current = _requireIncident(incidentId);
    if (!current.assignedResponderIds.contains(responderId)) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Responder is not assigned to this incident.',
      );
    }
    if (current.lifecycleState == EmergencyLifecycleState.acknowledged) {
      if (current.incident.acknowledgedBy == responderId) {
        return;
      }
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident has already been acknowledged by another responder.',
      );
    }
    if (!current.lifecycleState.isEscalatable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident cannot be acknowledged in its current state.',
      );
    }

    final now = DateTime.now().toUtc();
    final updated = _updateIncident(
      current,
      lifecycleState: EmergencyLifecycleState.acknowledged,
      acknowledgedBy: responderId,
      acknowledgedAt: now,
      updatedAt: now,
      newEvent: _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.acknowledged,
        actorUserId: responderId,
        createdAt: now,
      ),
    );
    _emit(updated);
  }

  @override
  Future<void> acknowledgeIncident(String incidentId) async {
    final responderId = initialResponderIds.isNotEmpty
        ? initialResponderIds.first
        : 'responder-1';
    await acknowledgeIncidentAs(
      incidentId: incidentId,
      responderId: responderId,
    );
  }

  @override
  Future<void> resolveIncident(
    String incidentId, {
    String? actorUserId,
  }) async {
    final current = _requireIncident(incidentId);
    if (current.lifecycleState == EmergencyLifecycleState.resolved) {
      return;
    }
    if (current.lifecycleState == EmergencyLifecycleState.closed) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Cannot resolve a closed incident.',
      );
    }

    final now = DateTime.now().toUtc();
    final actor = actorUserId ?? currentUserId;
    final updated = _updateIncident(
      current,
      lifecycleState: EmergencyLifecycleState.resolved,
      resolvedBy: actor,
      resolvedAt: now,
      updatedAt: now,
      newEvent: _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.resolved,
        actorUserId: actor,
        createdAt: now,
      ),
    );
    _emit(updated);
  }

  @override
  Future<void> closeIncident(String incidentId, {String? closureReason}) async {
    final current = _requireIncident(incidentId);
    if (current.lifecycleState == EmergencyLifecycleState.closed) {
      return;
    }
    if (current.lifecycleState != EmergencyLifecycleState.resolved) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Incident must be resolved before it can be closed.',
      );
    }

    final now = DateTime.now().toUtc();
    final updated = _updateIncident(
      current,
      lifecycleState: EmergencyLifecycleState.closed,
      closedBy: currentUserId,
      closedAt: now,
      closureReason: closureReason,
      updatedAt: now,
      newEvent: _newEvent(
        incidentId: incidentId,
        type: EmergencyTimelineEventType.closed,
        actorUserId: currentUserId,
        createdAt: now,
        metadata: closureReason != null ? {'closureReason': closureReason} : {},
      ),
    );
    _emit(updated);
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.close();
    }
    _controllers.clear();
  }

  EmergencyIncidentDetails _requireIncident(String incidentId) {
    final details = _incidents[incidentId];
    if (details == null) {
      throw const EmergencyFailure(
        EmergencyFailureCode.notFound,
        'Incident not found.',
      );
    }
    return details;
  }

  EmergencyIncidentDetails _updateIncident(
    EmergencyIncidentDetails current, {
    required EmergencyLifecycleState lifecycleState,
    required DateTime updatedAt,
    required EmergencyTimelineEvent newEvent,
    List<String>? notifiedRecipientIds,
    String? acknowledgedBy,
    DateTime? acknowledgedAt,
    String? resolvedBy,
    DateTime? resolvedAt,
    String? closedBy,
    DateTime? closedAt,
    String? closureReason,
  }) {
    final updated = current.copyWith(
      incident: Incident(
        id: current.incident.id,
        userId: current.incident.userId,
        status: lifecycleState.toSharedStatus(),
        location: current.incident.location,
        createdAt: current.incident.createdAt,
        acknowledgedBy: acknowledgedBy ?? current.incident.acknowledgedBy,
      ),
      lifecycleState: lifecycleState,
      notifiedRecipientIds: notifiedRecipientIds,
      acknowledgedAt: acknowledgedAt,
      resolvedBy: resolvedBy,
      resolvedAt: resolvedAt,
      closedBy: closedBy,
      closedAt: closedAt,
      closureReason: closureReason,
      updatedAt: updatedAt,
      events: List<EmergencyTimelineEvent>.unmodifiable([
        ...current.events,
        newEvent,
      ]),
    );
    _incidents[current.incident.id] = updated;
    return updated;
  }

  EmergencyTimelineEvent _newEvent({
    required String incidentId,
    required EmergencyTimelineEventType type,
    required String actorUserId,
    required DateTime createdAt,
    Map<String, Object?> metadata = const {},
  }) {
    _eventCounter += 1;
    return EmergencyTimelineEvent(
      id: 'evt-$_eventCounter',
      incidentId: incidentId,
      type: type,
      actorUserId: actorUserId,
      createdAt: createdAt,
      metadata: metadata,
    );
  }

  StreamController<EmergencyIncidentDetails> _controllerFor(String incidentId) {
    return _controllers.putIfAbsent(
      incidentId,
      () => StreamController<EmergencyIncidentDetails>.broadcast(),
    );
  }

  void _emit(EmergencyIncidentDetails details) {
    _controllers[details.incident.id]?.add(details);
  }
}
