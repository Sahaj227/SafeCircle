import 'package:flutter/material.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../../../data/datasources/firebase_api.dart';
import '../../location/services/location_service.dart';
import '../data/safety_reports_repository.dart';

const categories = {
  'STREETLIGHT': 'Broken streetlight',
  'PATHWAY': 'Poor pathway',
  'CLOSED_SAFE_PLACE': 'Closed safe place',
  'OTHER': 'Other infrastructure issue',
};

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.repo, required this.location});
  final SafetyReportsRepository repo;
  final LocationService location;
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _description = TextEditingController();
  late Future<List<Json>> _published = widget.repo.list();
  String _category = 'STREETLIGHT';
  String? _request;
  bool _share = false;
  bool _busy = false;
  bool _submitted = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final point = _share ? await widget.location.getCurrentLocation() : null;
      _request ??= 'report-${DateTime.now().microsecondsSinceEpoch}';
      await widget.repo.submit(_request!, _category, _description.text, point);
      if (mounted) {
        setState(() {
          _request = null;
          _description.clear();
          _submitted = true;
        });
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Community reports')),
    body: ScreenList(
      children: [
        Text(
          'Report a safety issue',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _category,
          decoration: const InputDecoration(labelText: 'Issue'),
          items: [
            for (final item in categories.entries)
              DropdownMenuItem(value: item.key, child: Text(item.value)),
          ],
          onChanged: (value) => setState(() {
            _category = value ?? 'OTHER';
            _request = null;
          }),
        ),
        TextField(
          controller: _description,
          maxLength: 500,
          maxLines: 4,
          onChanged: (_) => setState(() {
            _request = null;
            _submitted = false;
          }),
          decoration: const InputDecoration(
            labelText: 'Describe the infrastructure issue',
          ),
        ),
        SwitchListTile(
          value: _share,
          onChanged: (value) => setState(() {
            _share = value;
            _request = null;
          }),
          title: const Text('Include approximate area'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Submitting…' : 'Submit report'),
        ),
        if (_submitted)
          const InfoCard(
            title: 'Report received',
            body: 'Awaiting moderation.',
            icon: Icons.schedule,
          ),
        Text(
          'Moderated reports',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        FutureBuilder<List<Json>>(
          future: _published,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Column(
                children: [
                  LoadError(snapshot.error!),
                  TextButton(
                    onPressed: () =>
                        setState(() => _published = widget.repo.list()),
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.isEmpty) {
              return const InfoCard(
                title: 'No moderated reports',
                body: 'Public reports appear after review.',
                icon: Icons.flag_outlined,
              );
            }
            return Column(
              children: [
                for (final report in snapshot.data!)
                  InfoCard(
                    title: categories[report['category']] ?? 'Safety issue',
                    icon: Icons.flag_outlined,
                    body: "${report['status']} · ${report['description']}",
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
