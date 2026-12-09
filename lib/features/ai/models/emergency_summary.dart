class EmergencySummary {
  const EmergencySummary({
    required this.incidentId,
    required this.text,
    required this.locale,
    this.usedFallback = false,
  });
  final String incidentId;
  final String text;
  final String locale;
  final bool usedFallback;
}
