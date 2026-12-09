import '../../../data/models/incident.dart';
import '../models/incident_event.dart';

/// Fine-grained emergency lifecycle matching the backend state machine.
enum EmergencyLifecycleState {
  active,
  notificationPending,
  notified,
  acknowledged,
  resolved,
  closed;

  static EmergencyLifecycleState fromBackendString(String raw) {
    switch (raw.toUpperCase()) {
      case 'ACTIVE':
        return EmergencyLifecycleState.active;
      case 'NOTIFICATION_PENDING':
        return EmergencyLifecycleState.notificationPending;
      case 'NOTIFIED':
        return EmergencyLifecycleState.notified;
      case 'ACKNOWLEDGED':
        return EmergencyLifecycleState.acknowledged;
      case 'RESOLVED':
        return EmergencyLifecycleState.resolved;
      case 'CLOSED':
        return EmergencyLifecycleState.closed;
      default:
        return EmergencyLifecycleState.active;
    }
  }

  static EmergencyLifecycleState fromSharedStatus(IncidentStatus status) {
    switch (status) {
      case IncidentStatus.open:
        return EmergencyLifecycleState.active;
      case IncidentStatus.acknowledged:
        return EmergencyLifecycleState.acknowledged;
      case IncidentStatus.resolved:
        return EmergencyLifecycleState.resolved;
    }
  }

  IncidentStatus toSharedStatus() {
    switch (this) {
      case EmergencyLifecycleState.active:
      case EmergencyLifecycleState.notificationPending:
      case EmergencyLifecycleState.notified:
        return IncidentStatus.open;
      case EmergencyLifecycleState.acknowledged:
        return IncidentStatus.acknowledged;
      case EmergencyLifecycleState.resolved:
      case EmergencyLifecycleState.closed:
        return IncidentStatus.resolved;
    }
  }

  bool get isEscalatable =>
      this == EmergencyLifecycleState.active ||
      this == EmergencyLifecycleState.notificationPending ||
      this == EmergencyLifecycleState.notified;

  bool get isTerminal =>
      this == EmergencyLifecycleState.resolved ||
      this == EmergencyLifecycleState.closed;
}

enum EmergencyTimelineEventType {
  created,
  notificationPending,
  notificationDeliveryFailed,
  notified,
  escalated,
  acknowledged,
  resolved,
  closed;

  static EmergencyTimelineEventType fromBackendString(String raw) {
    switch (raw.toUpperCase()) {
      case 'CREATED':
        return EmergencyTimelineEventType.created;
      case 'NOTIFICATION_PENDING':
        return EmergencyTimelineEventType.notificationPending;
      case 'NOTIFICATION_DELIVERY_FAILED':
        return EmergencyTimelineEventType.notificationDeliveryFailed;
      case 'NOTIFIED':
        return EmergencyTimelineEventType.notified;
      case 'ESCALATED':
        return EmergencyTimelineEventType.escalated;
      case 'ACKNOWLEDGED':
        return EmergencyTimelineEventType.acknowledged;
      case 'RESOLVED':
        return EmergencyTimelineEventType.resolved;
      case 'CLOSED':
        return EmergencyTimelineEventType.closed;
      default:
        return EmergencyTimelineEventType.created;
    }
  }

  IncidentEventType? toSharedEventType() {
    switch (this) {
      case EmergencyTimelineEventType.created:
        return IncidentEventType.created;
      case EmergencyTimelineEventType.acknowledged:
        return IncidentEventType.acknowledged;
      case EmergencyTimelineEventType.resolved:
        return IncidentEventType.resolved;
      case EmergencyTimelineEventType.notificationPending:
      case EmergencyTimelineEventType.notificationDeliveryFailed:
      case EmergencyTimelineEventType.notified:
      case EmergencyTimelineEventType.escalated:
      case EmergencyTimelineEventType.closed:
        return null;
    }
  }
}

class EmergencyTimelineEvent {
  const EmergencyTimelineEvent({
    required this.id,
    required this.incidentId,
    required this.type,
    required this.actorUserId,
    required this.createdAt,
    this.metadata = const <String, Object?>{},
  });

  final String id;
  final String incidentId;
  final EmergencyTimelineEventType type;
  final String actorUserId;
  final DateTime createdAt;
  final Map<String, Object?> metadata;
}

class EmergencyIncidentDetails {
  const EmergencyIncidentDetails({
    required this.incident,
    required this.requestId,
    required this.lifecycleState,
    required this.assignedResponderIds,
    required this.notifiedRecipientIds,
    required this.escalationLevel,
    required this.updatedAt,
    required this.events,
    this.lastEscalatedAt,
    this.acknowledgedAt,
    this.resolvedBy,
    this.resolvedAt,
    this.closedBy,
    this.closedAt,
    this.closureReason,
  });

  final Incident incident;
  final String requestId;
  final EmergencyLifecycleState lifecycleState;
  final List<String> assignedResponderIds;
  final List<String> notifiedRecipientIds;
  final int escalationLevel;
  final DateTime updatedAt;
  final List<EmergencyTimelineEvent> events;
  final DateTime? lastEscalatedAt;
  final DateTime? acknowledgedAt;
  final String? resolvedBy;
  final DateTime? resolvedAt;
  final String? closedBy;
  final DateTime? closedAt;
  final String? closureReason;

  EmergencyIncidentDetails copyWith({
    Incident? incident,
    String? requestId,
    EmergencyLifecycleState? lifecycleState,
    List<String>? assignedResponderIds,
    List<String>? notifiedRecipientIds,
    int? escalationLevel,
    DateTime? updatedAt,
    List<EmergencyTimelineEvent>? events,
    DateTime? lastEscalatedAt,
    DateTime? acknowledgedAt,
    String? resolvedBy,
    DateTime? resolvedAt,
    String? closedBy,
    DateTime? closedAt,
    String? closureReason,
  }) {
    return EmergencyIncidentDetails(
      incident: incident ?? this.incident,
      requestId: requestId ?? this.requestId,
      lifecycleState: lifecycleState ?? this.lifecycleState,
      assignedResponderIds: assignedResponderIds ?? this.assignedResponderIds,
      notifiedRecipientIds: notifiedRecipientIds ?? this.notifiedRecipientIds,
      escalationLevel: escalationLevel ?? this.escalationLevel,
      updatedAt: updatedAt ?? this.updatedAt,
      events: events ?? this.events,
      lastEscalatedAt: lastEscalatedAt ?? this.lastEscalatedAt,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      resolvedBy: resolvedBy ?? this.resolvedBy,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      closedBy: closedBy ?? this.closedBy,
      closedAt: closedAt ?? this.closedAt,
      closureReason: closureReason ?? this.closureReason,
    );
  }
}
