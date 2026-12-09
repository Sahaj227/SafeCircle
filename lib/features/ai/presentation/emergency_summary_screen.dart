import 'package:flutter/material.dart';

import '../data/ai_repository.dart';
import '../data/ai_repository_errors.dart';
import '../models/emergency_summary.dart';
import 'widgets/ai_components.dart';

class EmergencySummaryScreen extends StatefulWidget {
  const EmergencySummaryScreen({
    required this.repository,
    required this.incidentId,
    this.locale = 'en',
    this.includeLocation = false,
    this.translate = false,
    super.key,
  });

  final AiRepository repository;
  final String incidentId;
  final String locale;
  final bool includeLocation;
  final bool translate;

  @override
  State<EmergencySummaryScreen> createState() => _EmergencySummaryScreenState();
}

class _EmergencySummaryScreenState extends State<EmergencySummaryScreen> {
  EmergencySummary? _summary;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final summary = await widget.repository.generateEmergencySummary(
        incidentId: widget.incidentId,
        locale: widget.locale,
        includeLocation: widget.includeLocation,
        translate: widget.translate,
      );
      if (!mounted) return;
      setState(() { _summary = summary; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => AiPageScaffold(
    title: 'Emergency summary',
    subtitle: 'A factual status update for this incident.',
    children: [
      if (_loading) const AiLoading(),
      if (_error != null) AiErrorPanel(message: _errorMessage(_error!), onRetry: _load),
      if (_summary case final summary?) ...[
        if (summary.source == 'fallback' || summary.source == 'mock')
          AiNotice(message: summary.source == 'mock'
              ? 'Showing sample data. Connect the AI repository to load this incident.'
              : 'AI summary is unavailable. This is the deterministic status summary.', icon: Icons.info_outline),
        AiMessageCard(title: 'Summary', message: summary.summary),
        AiInfoCard(title: 'Incident reference', value: summary.incidentReference),
        AiInfoCard(title: 'Incident status', value: humanizeStatus(summary.incidentStatus)),
        AiInfoCard(title: 'Timestamp', value: _formatDate(summary.createdAt)),
        AiInfoCard(title: 'Location sharing', value: humanizeStatus(summary.locationSharingStatus)),
        AiInfoCard(title: 'Notification sent', value: humanizeStatus(summary.notificationStatus.sent)),
        AiInfoCard(title: 'Notification delivered', value: humanizeStatus(summary.notificationStatus.delivered)),
        AiInfoCard(title: 'Responder acknowledgement', value: humanizeStatus(summary.responderAcknowledgementStatus)),
        AiInfoCard(title: 'Selected language', value: languageName(summary.selectedLanguage)),
        if (summary.translatedMessage.isNotEmpty)
          AiMessageCard(title: 'Translated summary', message: summary.translatedMessage),
        if (summary.translationStatus == 'unavailable')
          const AiNotice(message: 'A translation is not available. The original summary is shown.'),
      ],
    ],
  );
}

String _errorMessage(Object error) {
  if (error is AiAuthenticationException || error is AiPermissionException || error is AiRateLimitException) return error.message;
  if (error is AiNetworkException || error is AiServiceException || error is AiUnsupportedLanguageException) return error.message;
  return 'We could not load the summary. Your incident is unchanged. Try again.';
}

String _formatDate(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
