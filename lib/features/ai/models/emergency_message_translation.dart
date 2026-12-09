class EmergencyMessageTranslation {
  const EmergencyMessageTranslation({
    required this.messageId,
    required this.originalMessage,
    required this.translatedMessage,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.requiresUserReview,
    required this.translationStatus,
  });

  final String messageId;
  final String originalMessage;
  final String translatedMessage;
  final String sourceLanguage;
  final String targetLanguage;
  final bool requiresUserReview;
  /// `translated`, `fallback`, or `unchanged`.
  final String translationStatus;
}
