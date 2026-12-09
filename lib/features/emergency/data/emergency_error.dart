enum EmergencyFailureCode {
  unauthenticated,
  permissionDenied,
  invalidArgument,
  notFound,
  failedPrecondition,
  locationUnavailable,
  consentRequired,
  unknown,
}

class EmergencyFailure implements Exception {
  const EmergencyFailure(this.code, this.message);

  final EmergencyFailureCode code;
  final String message;

  static EmergencyFailureCode codeFromFirebase(String code) {
    switch (code) {
      case 'unauthenticated':
        return EmergencyFailureCode.unauthenticated;
      case 'permission-denied':
        return EmergencyFailureCode.permissionDenied;
      case 'invalid-argument':
        return EmergencyFailureCode.invalidArgument;
      case 'not-found':
        return EmergencyFailureCode.notFound;
      case 'failed-precondition':
        return EmergencyFailureCode.failedPrecondition;
      default:
        return EmergencyFailureCode.unknown;
    }
  }

  @override
  String toString() => 'EmergencyFailure(${code.name}): $message';
}
