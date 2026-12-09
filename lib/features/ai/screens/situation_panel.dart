import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/widgets/screen_widgets.dart';
import '../data/firebase_ai_repository.dart';

class SituationPanel extends StatefulWidget {
  const SituationPanel({
    super.key,
    required this.incidentId,
    required this.locale,
    required this.ai,
    required this.share,
  });
  final String incidentId;
  final String locale;
  final FirebaseAiRepository ai;
  final Future<void> Function(String) share;

  @override
  State<SituationPanel> createState() => _SituationPanelState();
}

class _SituationPanelState extends State<SituationPanel> {
  static const _device = MethodChannel('safecircle/device');
  final _speech = SpeechToText();
  final _draft = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  bool _armed = false;
  bool _starting = false;
  bool _listening = false;
  bool _busy = false;
  bool _foreground = true;
  int _generation = 0;
  int _step = 1;
  Timer? _restart;
  Timer? _sessionEnd;
  String? _question;
  String _base = '';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached ||
            (state == AppLifecycleState.inactive && !_starting)) {
          unawaited(_stop());
        }
      },
    );
  }

  Future<void> _stop() async {
    _generation++;
    _restart?.cancel();
    _sessionEnd?.cancel();
    if (mounted) {
      setState(() {
        _armed = false;
        _starting = false;
        _listening = false;
      });
    }
    if (_speech.isAvailable) await _speech.cancel();
  }

  void _speechUnavailable() {
    unawaited(_stop());
    if (mounted) {
      showNotice(
        context,
        'Private speech recognition is unavailable. You can type an update.',
      );
    }
  }

  void _scheduleNext() {
    if (!_armed || !_foreground) return;
    _restart?.cancel();
    _restart = Timer(const Duration(milliseconds: 450), () {
      if (_armed && _foreground) unawaited(_listen());
    });
  }

  Future<void> _start() async {
    if (_starting || _armed) return;
    setState(() => _starting = true);
    final generation = ++_generation;
    try {
      if (await _device.invokeMethod<bool>('supportsPrivateSpeech') != true) {
        if (mounted && generation == _generation) _speechUnavailable();
        return;
      }
      final ready = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
        onStatus: (status) {
          if (!mounted || !_armed) return;
          setState(() => _listening = status == SpeechToText.listeningStatus);
          if (status == SpeechToText.doneStatus) _scheduleNext();
        },
        onError: (error) {
          if (!mounted || !_armed) return;
          if (error.errorMsg == 'error_no_match' ||
              error.errorMsg == 'error_speech_timeout') {
            _scheduleNext();
          } else {
            _speechUnavailable();
          }
        },
      );
      if (!mounted || generation != _generation) return;
      if (!ready || !_foreground) {
        _speechUnavailable();
        return;
      }
      setState(() {
        _armed = true;
        _starting = false;
      });
      _sessionEnd = Timer(const Duration(minutes: 2), () => unawaited(_stop()));
      await _listen();
    } catch (_) {
      if (mounted && generation == _generation) _speechUnavailable();
    }
  }

  Future<void> _listen() async {
    if (_speech.isListening ||
        _draft.text.length >= 600 ||
        !_armed ||
        !_foreground) {
      return;
    }
    final generation = _generation;
    _base = _draft.text.trim();
    try {
      await _speech.listen(
        onResult: (result) {
          if (!mounted || !_armed || generation != _generation) return;
          final text = [
            _base,
            result.recognizedWords.trim(),
          ].where((value) => value.isNotEmpty).join(' ');
          final bounded = text.length <= 600
              ? text
              : text.substring(
                  0,
                  (text.codeUnitAt(599) & 0xfc00) == 0xd800 ? 599 : 600,
                );
          _draft.value = TextEditingValue(
            text: bounded,
            selection: TextSelection.collapsed(offset: bounded.length),
          );
          if (bounded.length >= 600) unawaited(_stop());
        },
        listenOptions: SpeechListenOptions(
          localeId: widget.locale == 'hi' ? 'hi-IN' : 'en-IN',
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 3),
          onDevice: true,
          partialResults: true,
          cancelOnError: true,
        ),
      );
      if (!mounted || !_armed || generation != _generation) {
        await _speech.cancel();
      }
    } catch (_) {
      if (mounted && generation == _generation) _speechUnavailable();
    }
  }

  Future<void> _ask() async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final question = await widget.ai.nextSituationQuestion(
        widget.incidentId,
        widget.locale,
        _step,
        _draftTopic(_draft.text),
      );
      if (mounted) {
        setState(() {
          _question = question;
          _step = (_step + 1).clamp(0, 2);
        });
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  String _draftTopic(String draft) {
    final text = draft.toLowerCase();
    if (RegExp(
      r'\b(hurt|injured|bleeding|medical|pain)\b|चोट|खून|दर्द',
    ).hasMatch(text)) {
      return 'MEDICAL';
    }
    if (RegExp(
      r'\b(entrance|gate|landmark|lost)\b|रास्ता|दरवाज़ा',
    ).hasMatch(text)) {
      return 'ACCESS';
    }
    if (RegExp(
      r'\b(unsafe|scared|following|threat)\b|असुरक्षित|डर',
    ).hasMatch(text)) {
      return 'SAFETY';
    }
    return 'GENERAL';
  }

  Future<void> _share() async {
    await _stop();
    if (!mounted) return;
    final draft = _draft.text.trim();
    if (draft.isEmpty) {
      showNotice(context, 'Add a situation update first.');
      return;
    }
    setState(() => _busy = true);
    await runAction(context, () async {
      await widget.share(draft);
      if (mounted) {
        showNotice(context, 'Update shared with assigned responders.');
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _generation++;
    _restart?.cancel();
    _sessionEnd?.cancel();
    if (_speech.isAvailable) unawaited(_speech.cancel());
    _lifecycle.dispose();
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, color: Color(0xff087365)),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  'Situation assistant',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            _question ??
                (widget.locale == 'hi'
                    ? 'क्या आप ऐसी जगह हैं जहाँ आप सुरक्षित रह सकते हैं?'
                    : 'Are you somewhere you can safely stay?'),
          ),
          TextButton(
            onPressed: _busy ? null : _ask,
            child: const Text('Ask another question'),
          ),
          TextField(
            controller: _draft,
            readOnly: _armed,
            maxLength: 600,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Draft for assigned responders',
            ),
          ),
          const Text(
            'Speech stays on this device. Only the text you choose to share leaves the app.',
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _starting
                ? null
                : _armed
                ? _stop
                : _start,
            icon: Icon(
              _armed ? Icons.mic : Icons.mic_none,
              color: _armed ? Colors.red : null,
            ),
            label: Text(
              _starting
                  ? 'Starting microphone…'
                  : _armed
                  ? _listening
                        ? 'Listening · Stop microphone'
                        : 'Microphone enabled · Stop'
                  : 'Enable microphone for 2 minutes',
            ),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _share,
            icon: const Icon(Icons.send_outlined),
            label: const Text('Share reviewed update'),
          ),
        ],
      ),
    ),
  );
}
