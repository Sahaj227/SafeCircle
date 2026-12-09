import 'package:flutter/material.dart';

import '../services/responder_controller.dart';

class ResponderIncidentDetailScreen extends StatelessWidget {
  const ResponderIncidentDetailScreen({
    super.key,
    required this.controller,
    required this.incidentId,
  });

  final ResponderController controller;
  final String incidentId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final assignment = controller.findAssignment(incidentId);
        final profile = controller.profile;

        return Scaffold(
          appBar: AppBar(title: Text('Incident $incidentId')),
          body: SafeArea(
            child: assignment == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Incident is no longer available or access is restricted.',
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (controller.errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: MaterialBanner(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.errorContainer,
                            content: Text(controller.errorMessage!),
                            actions: [
                              TextButton(
                                onPressed: controller.clearError,
                                child: const Text('Dismiss'),
                              ),
                            ],
                          ),
                        ),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Status: ${assignment.lifecycleState.name.toUpperCase()}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Escalation level: ${assignment.escalationLevel}',
                              ),
                              if (assignment.incident.acknowledgedBy != null)
                                Text(
                                  'Acknowledged by: ${assignment.incident.acknowledgedBy}',
                                ),
                              const SizedBox(height: 12),
                              if (profile != null && profile.canGoAvailable) ...[
                                Text(
                                  'Authorized Incident Location',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Lat: ${assignment.incident.location.latitude.toStringAsFixed(5)}, '
                                  'Lng: ${assignment.incident.location.longitude.toStringAsFixed(5)}',
                                ),
                                if (assignment.incident.location.accuracyMeters !=
                                    null)
                                  Text(
                                    'Accuracy: ±${assignment.incident.location.accuracyMeters!.round()} m',
                                  ),
                              ] else
                                const Text(
                                  'Location is restricted to verified, opted-in responders.',
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (assignment.canAcknowledge)
                        FilledButton.icon(
                          key: const Key('responder-acknowledge-button'),
                          onPressed: controller.isMutatingIncident
                              ? null
                              : () =>
                                    controller.acknowledgeIncident(incidentId),
                          icon: const Icon(Icons.verified_user),
                          label: Text(
                            controller.isMutatingIncident
                                ? 'Submitting...'
                                : 'Acknowledge Alert',
                          ),
                        ),
                      if (assignment.canAcknowledge && assignment.canResolve)
                        const SizedBox(height: 10),
                      if (assignment.canResolve)
                        OutlinedButton.icon(
                          key: const Key('responder-resolve-button'),
                          onPressed: controller.isMutatingIncident
                              ? null
                              : () => controller.resolveIncident(incidentId),
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Mark Resolved'),
                        ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
