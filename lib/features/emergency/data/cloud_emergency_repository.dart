import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';
import '../models/emergency_incident_details.dart';
import 'emergency_error.dart';
import 'emergency_lifecycle_repository.dart';

class CloudEmergencyRepository implements EmergencyLifecycleRepository {
  CloudEmergencyRepository({
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
  }) : _functions = functions ?? FirebaseFunctions.instance,
       _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;

  @override
  Future<Incident> createIncident({
    required String requestId,
    required LocationData location,
  }) async {
    try {
      final callable = _functions.httpsCallable('createIncident');
      final response = await callable.call<Map<String, dynamic>>({
        'requestId': requestId,
        'location': _serializeLocation(location),
      });
      return _parseIncidentMap(Map<String, dynamic>.from(response.data));
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to create SOS incident.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error creating incident: $e',
      );
    }
  }

  @override
  Stream<Incident> watchIncident(String incidentId) {
    return _firestore
        .collection('incidents')
        .doc(incidentId)
        .snapshots()
        .map((snap) {
          final data = snap.data();
          if (!snap.exists || data == null) {
            throw const EmergencyFailure(
              EmergencyFailureCode.notFound,
              'Incident not found.',
            );
          }
          return _parseIncidentMap({...data, 'id': snap.id});
        });
  }

  @override
  Future<EmergencyIncidentDetails> getIncidentDetails(String incidentId) async {
    try {
      final callable = _functions.httpsCallable('getIncident');
      final response = await callable.call<Map<String, dynamic>>({
        'incidentId': incidentId,
      });
      return _parseIncidentWithHistory(
        Map<String, dynamic>.from(response.data),
      );
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to load incident details.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error loading incident: $e',
      );
    }
  }

  @override
  Stream<EmergencyIncidentDetails> watchIncidentDetails(String incidentId) {
    final docRef = _firestore.collection('incidents').doc(incidentId);
    return docRef.snapshots().asyncMap((snap) async {
      final data = snap.data();
      if (!snap.exists || data == null) {
        throw const EmergencyFailure(
          EmergencyFailureCode.notFound,
          'Incident not found.',
        );
      }
      final eventsSnap = await docRef
          .collection('incident_events')
          .orderBy('createdAt', descending: false)
          .get();

      final events = eventsSnap.docs
          .map((doc) => _parseEventMap({...doc.data(), 'id': doc.id}))
          .toList(growable: false);

      return _parseIncidentDetailsMap({...data, 'id': snap.id}, events);
    });
  }

  @override
  Future<EmergencyIncidentDetails> triggerEscalation(
    String incidentId, {
    String? reason,
  }) async {
    try {
      final callable = _functions.httpsCallable('triggerEscalation');
      final response = await callable.call<Map<String, dynamic>>({
        'incidentId': incidentId,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      });
      final map = Map<String, dynamic>.from(response.data);
      return _parseIncidentDetailsMap(map, const []);
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to escalate incident.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error escalating incident: $e',
      );
    }
  }

  @override
  Future<void> acknowledgeIncident(String incidentId) async {
    try {
      final callable = _functions.httpsCallable('acknowledgeIncident');
      await callable.call<Object?>({'incidentId': incidentId});
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to acknowledge incident.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error acknowledging incident: $e',
      );
    }
  }

  @override
  Future<void> resolveIncident(String incidentId) async {
    try {
      final callable = _functions.httpsCallable('resolveIncident');
      await callable.call<Object?>({'incidentId': incidentId});
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to resolve incident.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error resolving incident: $e',
      );
    }
  }

  @override
  Future<void> closeIncident(String incidentId, {String? closureReason}) async {
    try {
      final callable = _functions.httpsCallable('closeIncident');
      await callable.call<Object?>({
        'incidentId': incidentId,
        if (closureReason != null && closureReason.isNotEmpty)
          'closureReason': closureReason,
      });
    } on FirebaseFunctionsException catch (e) {
      throw EmergencyFailure(
        EmergencyFailure.codeFromFirebase(e.code),
        e.message ?? 'Unable to close incident.',
      );
    } catch (e) {
      throw EmergencyFailure(
        EmergencyFailureCode.unknown,
        'Unexpected error closing incident: $e',
      );
    }
  }
}

Map<String, dynamic> _serializeLocation(LocationData location) {
  return {
    'latitude': location.latitude,
    'longitude': location.longitude,
    'capturedAt': location.capturedAt.toUtc().toIso8601String(),
    if (location.accuracyMeters != null)
      'accuracyMeters': location.accuracyMeters,
  };
}

Incident _parseIncidentMap(Map<String, dynamic> data) {
  final rawLocation = Map<String, dynamic>.from(
    data['location'] as Map? ?? const {},
  );
  final rawStatus = (data['status'] ?? 'ACTIVE').toString();
  final lifecycle = _parseLifecycleState(rawStatus);

  return Incident(
    id: (data['id'] ?? '').toString(),
    userId: (data['userId'] ?? '').toString(),
    status: lifecycle.toSharedStatus(),
    location: LocationData(
      latitude: (rawLocation['latitude'] as num).toDouble(),
      longitude: (rawLocation['longitude'] as num).toDouble(),
      capturedAt: _parseDateTime(rawLocation['capturedAt']),
      accuracyMeters: (rawLocation['accuracyMeters'] as num?)?.toDouble(),
    ),
    createdAt: _parseDateTime(data['createdAt']),
    acknowledgedBy: data['acknowledgedBy']?.toString(),
  );
}

EmergencyIncidentDetails _parseIncidentWithHistory(Map<String, dynamic> data) {
  final incidentMap = Map<String, dynamic>.from(
    data['incident'] as Map? ?? data,
  );
  final rawEvents = (data['events'] as List?) ?? const [];
  final events = rawEvents
      .whereType<Map>()
      .map((e) => _parseEventMap(Map<String, dynamic>.from(e)))
      .toList(growable: false);
  return _parseIncidentDetailsMap(incidentMap, events);
}

EmergencyIncidentDetails _parseIncidentDetailsMap(
  Map<String, dynamic> data,
  List<EmergencyTimelineEvent> events,
) {
  final incident = _parseIncidentMap(data);
  final rawStatus = (data['status'] ?? 'ACTIVE').toString();
  final lifecycle = _parseLifecycleState(rawStatus);

  return EmergencyIncidentDetails(
    incident: incident,
    requestId: (data['requestId'] ?? '').toString(),
    lifecycleState: lifecycle,
    assignedResponderIds: _parseStringList(data['assignedResponderIds']),
    notifiedRecipientIds: _parseStringList(data['notifiedRecipientIds']),
    escalationLevel: (data['escalationLevel'] as num?)?.toInt() ?? 0,
    updatedAt: data['updatedAt'] != null
        ? _parseDateTime(data['updatedAt'])
        : incident.createdAt,
    events: events,
    lastEscalatedAt: data['lastEscalatedAt'] != null
        ? _parseDateTime(data['lastEscalatedAt'])
        : null,
    acknowledgedAt: data['acknowledgedAt'] != null
        ? _parseDateTime(data['acknowledgedAt'])
        : null,
    resolvedBy: data['resolvedBy']?.toString(),
    resolvedAt: data['resolvedAt'] != null
        ? _parseDateTime(data['resolvedAt'])
        : null,
    closedBy: data['closedBy']?.toString(),
    closedAt: data['closedAt'] != null ? _parseDateTime(data['closedAt']) : null,
    closureReason: data['closureReason']?.toString(),
  );
}

EmergencyTimelineEvent _parseEventMap(Map<String, dynamic> data) {
  return EmergencyTimelineEvent(
    id: (data['id'] ?? '').toString(),
    incidentId: (data['incidentId'] ?? '').toString(),
    type: EmergencyTimelineEventType.fromBackendString(
      (data['type'] ?? 'CREATED').toString(),
    ),
    actorUserId: (data['actorUserId'] ?? '').toString(),
    createdAt: _parseDateTime(data['createdAt']),
    metadata: data['metadata'] is Map
        ? Map<String, Object?>.from(data['metadata'] as Map)
        : const <String, Object?>{},
  );
}

EmergencyLifecycleState _parseLifecycleState(String raw) {
  switch (raw.toLowerCase()) {
    case 'open':
      return EmergencyLifecycleState.active;
    case 'acknowledged':
      return EmergencyLifecycleState.acknowledged;
    case 'resolved':
      return EmergencyLifecycleState.resolved;
    default:
      return EmergencyLifecycleState.fromBackendString(raw);
  }
}

List<String> _parseStringList(Object? value) {
  if (value is! List) return const [];
  return value.map((item) => item.toString()).toList(growable: false);
}

DateTime _parseDateTime(Object? value) {
  if (value is Timestamp) {
    return value.toDate().toUtc();
  }
  if (value is DateTime) {
    return value.toUtc();
  }
  if (value is String) {
    return DateTime.parse(value).toUtc();
  }
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}
