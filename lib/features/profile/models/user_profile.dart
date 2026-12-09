import '../../../data/datasources/firebase_api.dart';

class UserProfile {
  const UserProfile({
    required this.userId,
    required this.displayName,
    this.preferredLocale,
    this.email = '',
    this.phoneNumber = '',
    this.emergencyInfo = '',
  });

  factory UserProfile.fromJson(String uid, Json data) => UserProfile(
    userId: uid,
    displayName: data['displayName'] as String? ?? '',
    preferredLocale: data['preferredLocale'] as String?,
    email: data['email'] as String? ?? '',
    phoneNumber: data['phoneNumber'] as String? ?? '',
    emergencyInfo: data['emergencyInfo'] as String? ?? '',
  );

  final String userId;
  final String displayName;
  final String? preferredLocale;
  final String email;
  final String phoneNumber;
  final String emergencyInfo;

  Json toJson() => {
    'displayName': displayName,
    'phoneNumber': phoneNumber,
    'preferredLocale': preferredLocale ?? 'en',
    'emergencyInfo': emergencyInfo,
  };
}
