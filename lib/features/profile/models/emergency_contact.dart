class EmergencyContact {
  const EmergencyContact({
    required this.id,
    required this.name,
    required this.phoneNumber,
    this.accountEmail = '',
  });

  final String id;
  final String name;
  final String phoneNumber;
  final String accountEmail;
}
