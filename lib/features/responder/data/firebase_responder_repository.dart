import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../data/models/incident.dart';
import '../../../data/models/location_data.dart';
import '../../../data/models/responder.dart';
import '../../emergency/data/emergency_error.dart';
import '../../emergency/data/emergency_repository.dart';
import '../../emergency/models/emergency_incident_details.dart';
import '../models/responder_incident_summary.dart';
import 'responder_repository.dart';

class FirebaseResponderRepository implements ResponderRepository {
  FirebaseResponderRepository({
    required this._emergencyRepository,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  final EmergencyRepository _emergencyRepository;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String _requireUid() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw const EmergencyFailure(
        EmergencyFailureCode.unauthenticated,
        'Responder authentication is required.',
      );
    }
    return uid;
  }

  @override
  Future<ResponderProfile> getResponderProfile() async {
    final uid = _requireUid();
    final snap = await _firestore.collection('responders').doc(uid).get();
    return _parseProfile(uid, snap.data());
  }

  @override
  Stream<ResponderProfile> watchResponderProfile() {
    final uid = _requireUid();
    return _firestore
        .collection('responders')
        .doc(uid)
        .snapshots()
        .map((snap) => _parseProfile(uid, snap.data()));
  }

  @override
  Future<ResponderProfile> setOptIn({required bool optedIn}) async {
    final uid = _requireUid();
    final ref = _firestore.collection('responders').doc(uid);
    await ref.set({
      'optedIn': optedIn,
      if (!optedIn) 'isAvailable': false,
    }, SetOptions(merge: true));
    final updated = await ref.get();
    return _parseProfile(uid, updated.data());
  }

  @override
  Future<ResponderProfile> setAvailability({required bool isAvailable}) async {
    final profile = await getResponderProfile();
    if (isAvailable && !profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.failedPrecondition,
        'Responder must be opted in and verified before becoming available.',
      );
    }

    final ref = _firestore
        .collection('responders')
        .doc(profile.responder.userId);
    await ref.set({'isAvailable': isAvailable}, SetOptions(merge: true));
    final updated = await ref.get();
    return _parseProfile(profile.responder.userId, updated.data());
  }

  @override
  Stream<List<ResponderAssignment>> watchAssignedIncidents() {
    final uid = _requireUid();
    return _firestore
        .collection('incidents')
        .where('assignedResponderIds', arrayContains: uid)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => _parseAssignment(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  @override
  Future<void> acknowledgeIncident(String incidentId) async {
    final profile = await getResponderProfile();
    if (!profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Only opted-in verified responders may acknowledge incidents.',
      );
    }
    await _emergencyRepository.acknowledgeIncident(incidentId);
  }

  @override
  Future<void> resolveIncident(String incidentId) async {
    final profile = await getResponderProfile();
    if (!profile.canGoAvailable) {
      throw const EmergencyFailure(
        EmergencyFailureCode.permissionDenied,
        'Only opted-in verified responders may resolve incidents.',
      );
    }
    await _emergencyRepository.resolveIncident(incidentId);
  }
}

ResponderProfile _parseProfile(String uid, Map<String, dynamic>? data) {
  final map = data ?? const <String, dynamic>{};
  return ResponderProfile(
    responder: Responder(
      userId: uid,
      isAvailable: map['isAvailable'] == true,
    ),
    verificationStatus: ResponderVerificationStatus.fromString(
      map['verificationStatus']?.toString(),
    ),
    optedIn: map['optedIn'] == true,
    displayName: map['displayName']?.toString(),
  );
}

ResponderAssignment _parseAssignment(String id, Map<String, dynamic> data) {
  final rawLocation = Map<String, dynamic>.from(
    data['location'] as Map? ?? const {},
  );
  final rawStatus = (data['status'] ?? 'ACTIVE').toString();
  final lifecycle = _parseLifecycle(rawStatus);

  return ResponderAssignment(
    incident: Incident(
      id: id,
      userId: (data['userId'] ?? '').toString(),
      status: lifecycle.toSharedStatus(),
      location: LocationData(
        latitude: (rawLocation['latitude'] as num).toDouble(),
        longitude: (rawLocation['longitude'] as num).toDouble(),
        capturedAt: _parseTimestamp(rawLocation['capturedAt']),
        accuracyMeters: (rawLocation['accuracyMeters'] as num?)?.toDouble(),
      ),
      createdAt: _parseTimestamp(data['createdAt']),
      acknowledgedBy: data['acknowledgedBy']?.toString(),
    ),
    lifecycleState: lifecycle,
    escalationLevel: (data['escalationLevel'] as num?)?.toInt() ?? 0,
  );
}

EmergencyLifecycleState _parseLifecycle(String raw) {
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

DateTime _parseTimestamp(Object? value) {
  if (value is Timestamp) return value.toDate().toUtc();
  if (value is DateTime) return value.toUtc();
  if (value is String) return DateTime.parse(value).toUtc();
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}
