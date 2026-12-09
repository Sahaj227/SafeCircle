import '../models/emergency_contact.dart';
import '../models/user_profile.dart';

abstract interface class ProfileRepository {
  Future<UserProfile?> getProfile();
  Future<void> updateProfile(UserProfile profile);
  Stream<List<EmergencyContact>> watchEmergencyContacts();
  Future<void> saveEmergencyContact(EmergencyContact contact);
  Future<void> deleteEmergencyContact(String contactId);
}
