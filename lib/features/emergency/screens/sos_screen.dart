import 'package:flutter/material.dart';

import '../models/emergency_incident_details.dart';
import '../services/emergency_controller.dart';
import '../widgets/discreet_sos_view.dart';
import '../widgets/incident_status_banner.dart';
import '../widgets/incident_timeline_list.dart';
import '../widgets/sos_trigger_card.dart';

class SosScreen extends StatelessWidget {
  const SosScreen({super.key, required this.controller});

  final EmergencyController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final active = controller.activeIncident;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              controller.isDiscreetMode ? 'Notes' : 'Emergency SOS',
            ),
            actions: [
              IconButton(
                key: const Key('discreet-mode-toggle'),
                tooltip: controller.isDiscreetMode
                    ? 'Switch to standard SOS view'
                    : 'Switch to discreet mode',
                icon: Icon(
                  controller.isDiscreetMode
                      ? Icons.visibility
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => controller.toggleDiscreetMode(),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (controller.isLoading) ...[
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                ] else ...[
                  if (controller.errorMessage != null)
                    _ErrorBanner(
                      message: controller.errorMessage!,
                      onDismiss: controller.clearError,
                    ),
                  if (controller.isDiscreetMode)
                    DiscreetSosView(
                      hasLocationConsent: controller.hasLocationConsent,
                      isSubmitting: controller.isSubmitting,
                      hasActiveIncident: active != null,
                      onTriggerDiscreetSos: controller.triggerSos,
                      onExitDiscreetMode: () =>
                          controller.toggleDiscreetMode(false),
                    )
                  else if (active == null)
                    SosTriggerCard(
                      hasLocationConsent: controller.hasLocationConsent,
                      isSubmitting: controller.isSubmitting,
                      hasPendingRetry: controller.pendingRequestId != null,
                      onConsentChanged: controller.setLocationConsent,
                      onTriggerSos: controller.triggerSos,
                    )
                  else ...[
                    IncidentStatusBanner(
                      details: active,
                      escalationSecondsRemaining:
                          controller.escalationSecondsRemaining,
                    ),
                    const SizedBox(height: 12),
                    _ActiveIncidentActions(
                      details: active,
                      isMutating: controller.isMutating,
                      onEscalate: () => controller.triggerEscalation(
                        reason: 'Manual escalation requested by user',
                      ),
                      onResolve: controller.resolveIncident,
                      onClose: () => controller.closeIncident(
                        closureReason: 'Closed by user',
                      ),
                      onStartNew: controller.resetSession,
                    ),
                    const SizedBox(height: 12),
                    IncidentTimelineList(events: active.events),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MaterialBanner(
        backgroundColor: colors.errorContainer,
        content: Text(
          message,
          style: TextStyle(color: colors.onErrorContainer),
        ),
        actions: [
          TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
        ],
      ),
    );
  }
}

class _ActiveIncidentActions extends StatelessWidget {
  const _ActiveIncidentActions({
    required this.details,
    required this.isMutating,
    required this.onEscalate,
    required this.onResolve,
    required this.onClose,
    required this.onStartNew,
  });

  final EmergencyIncidentDetails details;
  final bool isMutating;
  final VoidCallback onEscalate;
  final VoidCallback onResolve;
  final VoidCallback onClose;
  final VoidCallback onStartNew;

  @override
  Widget build(BuildContext context) {
    final state = details.lifecycleState;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (state.isEscalatable)
          OutlinedButton.icon(
            key: const Key('escalate-sos-button'),
            onPressed: isMutating ? null : onEscalate,
            icon: const Icon(Icons.trending_up),
            label: const Text('Escalate Now'),
          ),
        if (!state.isTerminal)
          FilledButton.icon(
            key: const Key('resolve-sos-button'),
            onPressed: isMutating ? null : onResolve,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Mark Resolved'),
          ),
        if (state == EmergencyLifecycleState.resolved)
          FilledButton.tonalIcon(
            key: const Key('close-sos-button'),
            onPressed: isMutating ? null : onClose,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Close Incident'),
          ),
        if (state == EmergencyLifecycleState.closed)
          OutlinedButton.icon(
            key: const Key('new-sos-button'),
            onPressed: onStartNew,
            icon: const Icon(Icons.refresh),
            label: const Text('Done'),
          ),
      ],
    );
  }
}
