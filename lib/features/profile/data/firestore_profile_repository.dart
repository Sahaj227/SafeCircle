import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/emergency_contact.dart';
import '../models/user_profile.dart';
import 'profile_repository.dart';

/// Firestore implementation scoped to the currently signed-in user.
class FirestoreProfileRepository implements ProfileRepository {
  FirestoreProfileRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  DocumentReference<Map<String, dynamic>> get _userDocument =>
      _firestore.collection('users').doc(_requireUid());

  CollectionReference<Map<String, dynamic>> get _contacts =>
      _userDocument.collection('emergency_contacts');

  @override
  Future<UserProfile?> getProfile() async {
    final snapshot = await _userDocument.get();
    if (!snapshot.exists) return null;
    final data = snapshot.data()!;
    return UserProfile(
      userId: snapshot.id,
      displayName: data['displayName'] as String? ?? '',
      preferredLocale: data['preferredLocale'] as String?,
    );
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    final uid = _requireUid();
    if (profile.userId != uid) {
      throw ArgumentError.value(profile.userId, 'profile.userId', 'Must match the signed-in user.');
    }
    final values = <String, Object?>{'displayName': profile.displayName.trim()};
    if (profile.preferredLocale == null) {
      values['preferredLocale'] = FieldValue.delete();
    } else {
      values['preferredLocale'] = profile.preferredLocale;
    }
    await _userDocument.set(values, SetOptions(merge: true));
  }

  @override
  Stream<List<EmergencyContact>> watchEmergencyContacts() =>
      _contacts.orderBy('name').snapshots().map(
        (snapshot) => snapshot.docs
            .map((document) => EmergencyContact(
                  id: document.id,
                  name: document.data()['name'] as String? ?? '',
                  phoneNumber: document.data()['phoneNumber'] as String? ?? '',
                ))
            .toList(growable: false),
      );

  @override
  Future<void> saveEmergencyContact(EmergencyContact contact) async {
    final reference = contact.id.isEmpty ? _contacts.doc() : _contacts.doc(contact.id);
    await reference.set({
      'name': contact.name.trim(),
      'phoneNumber': contact.phoneNumber.trim(),
    });
  }

  @override
  Future<void> deleteEmergencyContact(String contactId) =>
      _contacts.doc(contactId).delete();

  String _requireUid() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in to access profile data.');
    return uid;
  }
}
