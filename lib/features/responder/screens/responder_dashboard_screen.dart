import 'package:flutter/material.dart';

import '../models/responder_incident_summary.dart';
import '../services/responder_controller.dart';
import '../widgets/assigned_incident_card.dart';
import '../widgets/responder_status_header.dart';
import 'responder_incident_detail_screen.dart';

class ResponderDashboardScreen extends StatelessWidget {
  const ResponderDashboardScreen({super.key, required this.controller});

  final ResponderController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final profile = controller.profile;

        return Scaffold(
          appBar: AppBar(title: const Text('Responder Dashboard')),
          body: SafeArea(
            child: controller.isLoading && profile == null
                ? const Center(child: CircularProgressIndicator())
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
                      if (profile != null)
                        ResponderStatusHeader(
                          profile: profile,
                          isUpdating: controller.isUpdatingStatus,
                          onOptInChanged: controller.toggleOptIn,
                          onAvailabilityChanged: controller.toggleAvailability,
                        ),
                      const SizedBox(height: 16),
                      Text(
                        'Assigned SOS Alerts',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (profile != null && !profile.canGoAvailable)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Assigned incidents are hidden until you are verified and opted in.',
                            ),
                          ),
                        )
                      else if (controller.assignments.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No assigned SOS alerts right now.'),
                          ),
                        )
                      else
                        for (final assignment in controller.assignments)
                          AssignedIncidentCard(
                            assignment: assignment,
                            onTap: () => _openDetail(context, assignment),
                          ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  void _openDetail(BuildContext context, ResponderAssignment assignment) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResponderIncidentDetailScreen(
          controller: controller,
          incidentId: assignment.incident.id,
        ),
      ),
    );
  }
}
