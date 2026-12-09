import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/models/incident.dart';
import '../../ai/data/firebase_ai_repository.dart';
import '../../ai/screens/situation_panel.dart';
import '../../location/services/location_service.dart';
import '../../location/widgets/alert_map.dart';
import '../data/firebase_emergency_repository.dart';
import '../models/incident_event.dart';
import '../widgets/foreground_alert_tracking.dart';
import '../widgets/responding_map.dart';

class IncidentScreen extends StatefulWidget {
  const IncidentScreen({
    super.key,
    required this.id,
    required this.uid,
    required this.repo,
    required this.ai,
    required this.locale,
    required this.demo,
    this.location,
  });
  final String id;
  final String uid;
  final FirebaseEmergencyRepository repo;
  final FirebaseAiRepository ai;
  final String locale;
  final bool demo;
  final LocationService? location;
  @override
  State<IncidentScreen> createState() => _IncidentScreenState();
}

class _IncidentScreenState extends State<IncidentScreen> {
  late final Stream<Incident> _incident = widget.repo.watchIncident(widget.id);
  late final Stream<List<IncidentEvent>> _history = widget.repo.watchHistory(
    widget.id,
  );
  bool _busy = false;

  Future<void> _action(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, action);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Incident')),
    body: StreamBuilder<Incident>(
      stream: _incident,
      builder: (context, view) {
        if (view.hasError) return Center(child: LoadError(view.error!));
        final incident = view.data;
        if (incident == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final own = incident.userId == widget.uid;
        final acknowledged = incident.acknowledgedBy != null;
        final prefix = incident.id.length < 10
            ? incident.id
            : incident.id.substring(0, 10).toUpperCase();
        final heading = acknowledged && incident.isResponding
            ? 'Responder acknowledged'
            : incident.isResponding
            ? 'Emergency alert active'
            : incident.status.label;
        final fix = incident.location;
        return ScreenList(
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: incident.isResponding
                      ? const [Color(0xff281727), Color(0xff152137)]
                      : const [ink, Color(0xff203953)],
                ),
                border: Border.all(
                  color: incident.isResponding
                      ? const Color(0x66ff4264)
                      : const Color(0x33527a9a),
                ),
                boxShadow: [
                  BoxShadow(
                    color: incident.isResponding
                        ? const Color(0x33f92f61)
                        : const Color(0x22122338),
                    blurRadius: 28,
                    offset: const Offset(0, 8),
                  ),
                ],
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.demo
                        ? 'SIMULATED ALERT  •  INC-$prefix'
                        : 'INC-$prefix',
                    style: const TextStyle(
                      color: Color(0xffc7dbe5),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    heading,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (heading.toLowerCase() !=
                      incident.status.label.toLowerCase()) ...[
                    const SizedBox(height: 8),
                    Text(
                      incident.status.label,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
            if (fix == null)
              const InfoCard(
                title: 'Location',
                icon: Icons.location_off_outlined,
                body: 'No location is currently shared.',
              )
            else if (!own && widget.location != null)
              RespondingMap(
                destination: fix,
                incidentId: incident.id,
                repo: widget.repo,
                location: widget.location!,
              )
            else
              AlertMap(fix: fix, alert: incident.isResponding),
            if (!own) ...[
              InfoCard(
                title: incident.reporterName.isEmpty
                    ? 'Person requesting help'
                    : incident.reporterName,
                icon: Icons.person_outline,
                body: incident.reporterPhone.isEmpty
                    ? 'No callback number shared.'
                    : 'Callback · ${incident.reporterPhone}',
              ),
              InfoCard(
                title: 'Situation update',
                icon: Icons.chat_outlined,
                body: incident.userContext.isEmpty
                    ? 'Waiting for the person to share an update.'
                    : incident.userContext,
              ),
              if (fix != null)
                Text('Location fix: ${localTime(context, fix.capturedAt)}'),
            ],
            if (own &&
                !widget.demo &&
                widget.location != null &&
                incident.isResponding &&
                incident.locationSharingStatus == 'SHARED')
              ForegroundAlertTracking(
                key: ValueKey(incident.id),
                id: incident.id,
                repo: widget.repo,
                location: widget.location!,
              ),
            if (own && incident.isResponding)
              SituationPanel(
                incidentId: incident.id,
                locale: widget.locale,
                ai: widget.ai,
                share: (text) => widget.repo.shareContext(incident.id, text),
              ),
            InfoCard(
              title: 'Trusted contacts',
              icon: Icons.people_outline,
              body:
                  '${incident.contactsReached} of ${incident.contactCount} alerts accepted or received.',
            ),
            InfoCard(
              title: 'Nearby responders',
              icon: Icons.shield_outlined,
              body:
                  '${incident.responderCount} assigned · ${incident.respondersReached} alerts accepted or received.',
            ),
            InfoCard(
              title: 'Delivery',
              icon: Icons.notifications_outlined,
              body:
                  '${incident.deliveredCount} confirmed receipts · ${incident.failedCount} dispatch failures.',
            ),
            if (incident.isResponding && !acknowledged && !own)
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _action(
                        () => widget.repo.acknowledgeIncident(incident.id),
                      ),
                child: const Text('Acknowledge incident'),
              ),
            if (incident.isResponding &&
                !acknowledged &&
                own &&
                widget.demo &&
                incident.responderCount > 0)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _action(
                        () => widget.repo.demoAcknowledge(incident.id),
                      ),
                child: const Text('Simulate responder acknowledgement'),
              ),
            if (own && fix != null)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _action(() => widget.repo.stopSharing(incident.id)),
                child: const Text('Stop sharing location'),
              ),
            if (incident.isResponding)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _action(
                        () => widget.repo.resolveIncident(incident.id),
                      ),
                child: const Text('Mark resolved'),
              ),
            if (own && incident.status == IncidentStatus.resolved)
              FilledButton(
                onPressed: _busy
                    ? null
                    : () =>
                          _action(() => widget.repo.closeIncident(incident.id)),
                child: const Text('Close incident'),
              ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _action(() async {
                      final summary = await widget.ai.generateEmergencySummary(
                        incidentId: incident.id,
                        locale: widget.locale,
                      );
                      if (context.mounted) {
                        await showDialog<void>(
                          context: context,
                          builder: (dialog) => AlertDialog(
                            title: Text(
                              summary.usedFallback
                                  ? 'Incident summary · standard wording'
                                  : 'Incident summary',
                            ),
                            content: SelectableText(summary.text),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialog),
                                child: const Text('Done'),
                              ),
                            ],
                          ),
                        );
                      }
                    }),
              icon: const Icon(Icons.notes),
              label: const Text('Review incident summary'),
            ),
            Text(
              'Incident history',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            StreamBuilder<List<IncidentEvent>>(
              stream: _history,
              builder: (context, events) {
                if (events.hasError) return LoadError(events.error!);
                if (!events.hasData) return const LinearProgressIndicator();
                return Column(
                  children: [
                    for (final event in events.data!)
                      ListTile(
                        leading: const Icon(Icons.circle_outlined, size: 16),
                        title: Text(
                          event.type.replaceAll('_', ' ').toLowerCase(),
                        ),
                        trailing: Text(localTime(context, event.createdAt)),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    ),
  );
}
