class UserProfile {
  const UserProfile({
    required this.userId,
    required this.displayName,
    this.preferredLocale,
  });

  final String userId;
  final String displayName;
  final String? preferredLocale;
}
