import '../../../data/models/incident.dart';
import '../../../data/models/responder.dart';
import '../../emergency/models/emergency_incident_details.dart';

enum ResponderVerificationStatus {
  unverified,
  pendingApproval,
  verified,
  suspended;

  static ResponderVerificationStatus fromString(String? raw) {
    switch (raw?.toLowerCase()) {
      case 'verified':
        return ResponderVerificationStatus.verified;
      case 'pending_approval':
      case 'pendingapproval':
        return ResponderVerificationStatus.pendingApproval;
      case 'suspended':
        return ResponderVerificationStatus.suspended;
      default:
        return ResponderVerificationStatus.unverified;
    }
  }
}

class ResponderProfile {
  const ResponderProfile({
    required this.responder,
    required this.verificationStatus,
    required this.optedIn,
    this.displayName,
  });

  final Responder responder;
  final ResponderVerificationStatus verificationStatus;
  final bool optedIn;
  final String? displayName;

  bool get isVerified =>
      verificationStatus == ResponderVerificationStatus.verified;

  bool get canGoAvailable => isVerified && optedIn;

  ResponderProfile copyWith({
    Responder? responder,
    ResponderVerificationStatus? verificationStatus,
    bool? optedIn,
    String? displayName,
  }) {
    return ResponderProfile(
      responder: responder ?? this.responder,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      optedIn: optedIn ?? this.optedIn,
      displayName: displayName ?? this.displayName,
    );
  }
}

class ResponderAssignment {
  const ResponderAssignment({
    required this.incident,
    required this.lifecycleState,
    required this.escalationLevel,
    this.distanceMeters,
  });

  final Incident incident;
  final EmergencyLifecycleState lifecycleState;
  final int escalationLevel;
  final double? distanceMeters;

  bool get canAcknowledge =>
      lifecycleState == EmergencyLifecycleState.active ||
      lifecycleState == EmergencyLifecycleState.notificationPending ||
      lifecycleState == EmergencyLifecycleState.notified;

  bool get canResolve => !lifecycleState.isTerminal;
}
