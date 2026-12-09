import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/widgets/screen_widgets.dart';
import '../data/firebase_ai_repository.dart';

const _english = [
  'I need help.',
  'Please contact my emergency contact.',
  'I feel unsafe.',
  'I need assistance.',
  'Please help me reach a safe location.',
];
const _hindi = [
  'मुझे मदद चाहिए।',
  'कृपया मेरे आपातकालीन संपर्क से संपर्क करें।',
  'मुझे असुरक्षित महसूस हो रहा है।',
  'मुझे सहायता चाहिए।',
  'कृपया किसी सुरक्षित स्थान तक पहुँचने में मेरी मदद करें।',
];

class MessageReviewScreen extends StatefulWidget {
  const MessageReviewScreen({super.key, required this.repo});
  final FirebaseAiRepository repo;
  @override
  State<MessageReviewScreen> createState() => _MessageReviewScreenState();
}

class _MessageReviewScreenState extends State<MessageReviewScreen> {
  final _message = TextEditingController();
  final _suggested = TextEditingController();
  bool _translate = false;
  bool _busy = false;
  bool _fallback = false;
  bool _editing = false;
  String _language = 'en';
  String _category = 'UNSAFE';
  String? _original;
  String? _approved;
  int _phrase = 0;

  @override
  void dispose() {
    _message.dispose();
    _suggested.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _approved = null;
      _original = null;
    });
    await runAction(context, () async {
      final choices = _language == 'en' ? _english : _hindi;
      final result = _translate
          ? await widget.repo.translate(
              choices[_phrase],
              _language,
              _language == 'en' ? 'hi' : 'en',
            )
          : await widget.repo.format(_message.text, _language, _category);
      if (!mounted) return;
      setState(() {
        _original = result['originalMessage'] as String;
        _suggested.text =
            result[_translate ? 'translatedMessage' : 'formattedMessage']
                as String;
        _fallback = result['usedFallback'] == true;
        _editing = false;
      });
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final phrases = _language == 'en' ? _english : _hindi;
    return Scaffold(
      appBar: AppBar(title: const Text('Message review')),
      body: ScreenList(
        children: [
          Text(
            'Emergency communication',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const Text(
            'Review the text and approve it before you copy it to share.',
          ),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Format')),
              ButtonSegment(value: true, label: Text('Translate')),
            ],
            selected: {_translate},
            onSelectionChanged: _busy
                ? null
                : (values) => setState(() {
                    _translate = values.first;
                    _original = null;
                    _approved = null;
                  }),
          ),
          DropdownButtonFormField<String>(
            initialValue: _language,
            decoration: const InputDecoration(labelText: 'Message language'),
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'hi', child: Text('Hindi')),
            ],
            onChanged: (value) => setState(() => _language = value ?? 'en'),
          ),
          if (_translate)
            DropdownButtonFormField<int>(
              initialValue: _phrase,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Emergency phrase'),
              items: [
                for (var i = 0; i < phrases.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(phrases[i], overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() => _phrase = value ?? 0),
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Emergency category',
              ),
              items: const [
                DropdownMenuItem(value: 'UNSAFE', child: Text('Unsafe')),
                DropdownMenuItem(value: 'MEDICAL', child: Text('Medical')),
                DropdownMenuItem(value: 'OTHER', child: Text('Other')),
              ],
              onChanged: (value) =>
                  setState(() => _category = value ?? 'UNSAFE'),
            ),
            TextField(
              controller: _message,
              maxLength: 600,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Your message'),
            ),
          ],
          FilledButton(
            onPressed: _busy ? null : _generate,
            child: Text(
              _busy
                  ? 'Preparing…'
                  : _translate
                  ? 'Review translation'
                  : 'Review suggestion',
            ),
          ),
          if (_original case final String original) ...[
            InfoCard(
              title: 'Original message',
              body: original,
              icon: Icons.chat_bubble_outline,
            ),
            TextField(
              controller: _suggested,
              readOnly: !_editing,
              maxLines: null,
              decoration: InputDecoration(
                labelText: _fallback
                    ? 'Standard fallback'
                    : _translate
                    ? 'Translation'
                    : 'Suggestion',
              ),
              onChanged: (_) => setState(() => _approved = null),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () => setState(() => _approved = _suggested.text),
                  child: Text(_translate ? 'Use translation' : 'Use message'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _editing = true;
                    _approved = null;
                  }),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    if (_translate) {
                      _original = null;
                      _approved = null;
                    } else {
                      _approved = original;
                    }
                  }),
                  child: Text(_translate ? 'Cancel' : 'Keep original'),
                ),
              ],
            ),
          ],
          if (_approved case final String text)
            OutlinedButton.icon(
              onPressed: text.trim().isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        showNotice(context, 'Approved text copied.');
                      }
                    },
              icon: const Icon(Icons.copy),
              label: const Text('Copy approved message'),
            ),
        ],
      ),
    );
  }
}
