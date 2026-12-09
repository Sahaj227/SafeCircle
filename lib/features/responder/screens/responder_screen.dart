import 'package:flutter/material.dart';
import '../../../core/services/notifications/firebase_notifications.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/datasources/firebase_api.dart';
import '../../location/services/location_service.dart';
import '../data/responder_repository.dart';

class ResponderScreen extends StatefulWidget {
  const ResponderScreen({
    super.key,
    required this.repo,
    required this.notifications,
    required this.location,
    required this.openIncident,
    this.responderOnly = true,
    this.enablePush,
  });
  final ResponderRepository repo;
  final FirebaseNotifications notifications;
  final LocationService location;
  final void Function(String) openIncident;
  final bool responderOnly;
  final Future<void> Function()? enablePush;
  @override
  State<ResponderScreen> createState() => _ResponderScreenState();
}

class _ResponderScreenState extends State<ResponderScreen> {
  late final _status = widget.repo.watchStatus();
  late final _alerts = widget.notifications.inbox();
  bool _busy = false;

  Future<void> _action(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, task);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.responderOnly ? 'Responder dashboard' : 'Alert inbox'),
    ),
    body: ScreenList(
      children: [
        if (widget.responderOnly)
          StreamBuilder<Json?>(
            stream: _status,
            builder: (context, snapshot) {
              if (snapshot.hasError) return LoadError(snapshot.error!);
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              final status = snapshot.data;
              final verified = status?['isVerified'] == true;
              final optedIn = status?['isOptedIn'] == true;
              final available = status?['isAvailable'] == true;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoCard(
                    title: verified
                        ? 'Verified responder'
                        : optedIn
                        ? 'Verification pending'
                        : 'Join the responder network',
                    body: verified
                        ? 'Share one on-duty location fix for up to 15 minutes.'
                        : 'A SafeCircle staff member reviews responder applications.',
                    icon: Icons.verified_user_outlined,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    value: optedIn,
                    onChanged: _busy
                        ? null
                        : (value) => _action(() => widget.repo.optIn(value)),
                    title: const Text('Opt in as a responder'),
                  ),
                  if (verified && optedIn) ...[
                    if (widget.enablePush case final enablePush?)
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _action(enablePush),
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: const Text('Enable responder push alerts'),
                      ),
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _action(() async {
                              await widget.repo.setAvailability(
                                await widget.location.getCurrentLocation(),
                              );
                            }),
                      child: Text(
                        available
                            ? 'Refresh on-duty location'
                            : 'Share location and go on duty',
                      ),
                    ),
                    if (available)
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _action(
                                () => widget.repo.setAvailability(null),
                              ),
                        child: const Text('Go off duty'),
                      ),
                  ],
                  if (optedIn && !verified)
                    SelectableText('Application ID: ${widget.repo.uid}'),
                ],
              );
            },
          ),
        StreamBuilder<List<InboxAlert>>(
          stream: _alerts,
          builder: (context, snapshot) {
            if (snapshot.hasError) return LoadError(snapshot.error!);
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final alerts = snapshot.data!
                .where(
                  (alert) =>
                      alert.status != 'CANCELED' &&
                      (!widget.responderOnly ||
                          alert.type == 'RESPONDER_ALERT'),
                )
                .toList();
            if (alerts.isEmpty) {
              return const InfoCard(
                title: 'No alerts yet',
                body: 'New alerts will appear here.',
                icon: Icons.inbox_outlined,
              );
            }
            return Column(
              children: [
                for (final alert in alerts)
                  Card(
                    child: ListTile(
                      title: Text(alert.title),
                      subtitle: Text(
                        [
                          if (alert.demo) 'Demo',
                          alert.status.toLowerCase(),
                          if (alert.acknowledged) 'acknowledged',
                          localTime(context, alert.createdAt),
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy
                          ? null
                          : () => _action(() async {
                              await widget.notifications.recordDelivery(
                                alert.id,
                              );
                              if (!mounted) return;
                              if (alert.type == 'RESPONDER_ALERT' ||
                                  alert.type == 'RESPONDER_ACKNOWLEDGED') {
                                widget.openIncident(alert.reference);
                              } else {
                                showNotice(this.context, 'Receipt confirmed');
                              }
                            }),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
