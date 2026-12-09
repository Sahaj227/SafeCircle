class FormattedEmergencyMessage {
  const FormattedEmergencyMessage({
    required this.originalMessage,
    required this.formattedMessage,
    required this.language,
    required this.requiresUserReview,
    required this.source,
    this.selectedEmergencyCategory,
  });

  final String originalMessage;
  final String formattedMessage;
  final String language;
  /// Passed through unchanged from the user's selection.
  final String? selectedEmergencyCategory;
  final bool requiresUserReview;
  final String source;
}
