import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/datasources/firebase_api.dart';
import '../models/emergency_contact.dart';
import '../models/user_profile.dart';
import 'profile_repository.dart';

class FirebaseProfileRepository implements ProfileRepository {
  FirebaseProfileRepository(this.api, this.uid, {this.local = false});

  final FirebaseApi api;
  final String uid;
  final bool local;
  final _storage = SharedPreferencesAsync();
  String get _key => 'safecircle.profile.$uid';

  Stream<UserProfile?> watchProfile() => api.firestore
      .doc('users/$uid')
      .snapshots()
      .map((doc) => doc.exists ? UserProfile.fromJson(uid, doc.data()!) : null);

  Future<void> registerProfile(UserProfile profile) async {
    if (local) {
      await _storage.setString(
        _key,
        jsonEncode({...profile.toJson(), 'email': profile.email}),
      );
      return;
    }
    await api.call('registerUser', profile.toJson());
  }

  @override
  Future<UserProfile?> getProfile() async {
    if (local) {
      final saved = await _storage.getString(_key);
      return saved == null
          ? null
          : UserProfile.fromJson(uid, json(jsonDecode(saved)));
    }
    final row = await api.call('getCurrentUser');
    return row == null ? null : UserProfile.fromJson(uid, json(row));
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    if (local) {
      await registerProfile(profile);
      return;
    }
    await api.call('updateProfile', profile.toJson());
  }

  @override
  Stream<List<EmergencyContact>> watchEmergencyContacts() => api.firestore
      .collection('users/$uid/emergency_contacts')
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            EmergencyContact(
              id: doc.id,
              name: doc.get('name') as String,
              phoneNumber: doc.get('phoneNumber') as String,
              accountEmail: doc.data()['accountEmail'] as String? ?? '',
            ),
        ],
      );

  @override
  Future<void> saveEmergencyContact(EmergencyContact contact) async {
    await api.call('addEmergencyContact', {
      if (contact.id.isNotEmpty) 'contactId': contact.id,
      'name': contact.name,
      'phoneNumber': contact.phoneNumber,
      'accountEmail': contact.accountEmail,
    });
  }

  @override
  Future<void> deleteEmergencyContact(String contactId) async {
    await api.call('removeEmergencyContact', {'contactId': contactId});
  }
}
