class AiNetworkException implements Exception {
  const AiNetworkException([this.message = 'Connection problem. Check your internet and try again.']);
  final String message;
}

class AiUnsupportedLanguageException implements Exception {
  const AiUnsupportedLanguageException([this.message = 'That language is not supported yet.']);
  final String message;
}

class AiServiceException implements Exception {
  const AiServiceException([this.message = 'The AI service is unavailable. Your original message is unchanged.']);
  final String message;
}

class AiAuthenticationException implements Exception {
  const AiAuthenticationException([this.message = 'Sign in to use this feature.']);
  final String message;
}

class AiPermissionException implements Exception {
  const AiPermissionException([this.message = 'You are not allowed to view this incident.']);
  final String message;
}

class AiRateLimitException implements Exception {
  const AiRateLimitException([this.message = 'Too many requests. Please wait a moment and try again.']);
  final String message;
}
