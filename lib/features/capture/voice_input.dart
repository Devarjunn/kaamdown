import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../mascot/mascot_boot_screen.dart';
import '../mascot/mascot_widget.dart';
import '../settings/device_profile.dart';
import '../speech/spoken_language_sheet.dart';
import '../speech/spoken_languages.dart';
import '../today/widgets/task_cards.dart';

enum _Phase { starting, listening, paused, processing, failed }

/// Strict on-device voice capture with spoken language selection, live partials,
/// accumulated multi-segment dictation, and safe language switching without
/// losing prior transcript words. Zero audio is uploaded or persisted.
class VoiceInput extends StatefulWidget {
  const VoiceInput({
    required this.onWords,
    required this.onType,
    required this.onCancel,
    this.initialLocale,
    super.key,
  });

  final ValueChanged<String> onWords;
  final VoidCallback onType, onCancel;
  final String? initialLocale;

  @override
  State<VoiceInput> createState() => _VoiceInputState();
}

class _VoiceInputState extends State<VoiceInput> {
  static const _channel = MethodChannel('kaamdown/device_speech');
  final _level = ValueNotifier<double>(0);
  final _seconds = ValueNotifier<int>(0);
  final _clock = Stopwatch();
  final _packs = SpeechPackController();
  final _segments = <String>[];
  String _livePartial = '';
  String _locale = 'en-IN';
  Timer? _timer;
  _Phase _phase = _Phase.starting;
  String? _failure;
  bool _leaving = false;
  bool _initializedLocale = false;
  bool _switchingLocale = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_event);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedLocale) {
      _initializedLocale = true;
      _locale =
          widget.initialLocale ??
          ProfileScope.of(context)?.spokenLocale ??
          'en-IN';
      _start();
    }
  }

  String get _combinedWords {
    final parts = [
      ..._segments,
      if (_livePartial.trim().isNotEmpty) _livePartial.trim(),
    ];
    return parts.join(' ').trim();
  }

  Future<void> _event(MethodCall event) async {
    if (!mounted || _leaving) return;
    if (event.method.startsWith('download')) {
      _packs.handleEvent(event);
      return;
    }
    if (_phase == _Phase.failed) return;
    switch (event.method) {
      case 'ready':
        if (_phase != _Phase.starting) return;
        _clock
          ..reset()
          ..start();
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          _seconds.value = _clock.elapsed.inSeconds.clamp(0, 120);
        });
        setState(() => _phase = _Phase.listening);
      case 'level':
        if (_phase == _Phase.listening &&
            !MediaQuery.disableAnimationsOf(context)) {
          _level.value = ((event.arguments as double) / 12).clamp(0.0, 1.0);
        }
      case 'partial':
        final text = (event.arguments as String?)?.trim() ?? '';
        if (text.isNotEmpty && mounted) {
          setState(() => _livePartial = text);
        }
      case 'processing':
        _timer?.cancel();
        setState(() => _phase = _Phase.processing);
    }
  }

  Future<void> _start() async {
    _seconds.value = 0;
    _level.value = 0;
    _livePartial = '';
    setState(() {
      _phase = _Phase.starting;
      _failure = null;
    });
    try {
      final words = await _channel.invokeMethod<String>('listen', {
        'locale': _locale,
      });
      if (!mounted || _leaving) return;
      if (_switchingLocale) return;
      final clean = words?.trim() ?? '';
      if (clean.isNotEmpty) {
        _segments.add(clean);
        _livePartial = '';
        _leaving = true;
        widget.onWords(_combinedWords);
        return;
      }
      if (_segments.isNotEmpty) {
        setState(() {
          _phase = _Phase.paused;
          _failure = null;
        });
        return;
      }
      _fail('unclear');
    } on PlatformException catch (error) {
      if (_switchingLocale) return;
      if (error.code == 'cancelled' && _segments.isNotEmpty) {
        if (mounted) {
          setState(() {
            _phase = _Phase.paused;
            _failure = null;
          });
        }
        return;
      }
      _fail(error.code);
    } on MissingPluginException {
      _fail('unavailable');
    }
  }

  void _fail(String code) {
    if (!mounted || _leaving) return;
    _timer?.cancel();
    setState(() {
      _phase = _Phase.failed;
      _failure = code;
    });
  }

  Future<void> _command(String name) async {
    try {
      await _channel.invokeMethod<void>(name);
    } on PlatformException {
      _fail('unavailable');
    } on MissingPluginException {
      _fail('unavailable');
    }
  }

  Future<void> _switchLanguage() async {
    final wasActive = _phase == _Phase.listening || _phase == _Phase.starting;
    if (wasActive) {
      _switchingLocale = true;
      _timer?.cancel();
      if (_livePartial.trim().isNotEmpty) {
        _segments.add(_livePartial.trim());
        _livePartial = '';
      }
      await _command('cancel');
      _switchingLocale = false;
      if (mounted) setState(() => _phase = _Phase.paused);
    }
    if (!mounted) return;
    final picked = await showSpokenLanguageSheet(
      context,
      selectedLocale: _locale,
      controller: _packs,
    );
    if (!mounted) return;
    if (picked != null && picked != _locale) {
      setState(() => _locale = picked);
      final profile = ProfileScope.of(context);
      if (profile != null) {
        profile.change(() => profile.spokenLocale = picked);
      }
    }
    if (wasActive || picked != null) {
      await _start();
    }
  }

  void _finishWithAccumulated() {
    if (_leaving) return;
    final text = _combinedWords;
    if (text.isEmpty) {
      _fail('unclear');
      return;
    }
    _leaving = true;
    _timer?.cancel();
    unawaited(_command('cancel'));
    widget.onWords(text);
  }

  void _leave(VoidCallback action) {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    _segments.clear();
    _livePartial = '';
    unawaited(_command('cancel'));
    action();
  }

  @override
  void dispose() {
    _leaving = true;
    _timer?.cancel();
    _segments.clear();
    _livePartial = '';
    _channel.setMethodCallHandler(null);
    unawaited(_command('cancel'));
    _packs.dispose();
    _level.dispose();
    _seconds.dispose();
    super.dispose();
  }

  String get _message => switch (_failure) {
    'denied' => 'Allow microphone access in Android settings, then try again. You can also type.',
    'language_missing' =>
      'The offline pack for ${spokenLanguageFor(_locale).englishName} is not installed yet. Download it, choose another language, or type instead.',
    'language_unsupported' =>
      '${spokenLanguageFor(_locale).englishName} is not supported offline on this device. Choose another language or type instead.',
    'cancelled' => 'Listening stopped when you left the app.',
    'unclear' =>
      'No clear words came through. Please try again or type a note.',
    _ => 'On-device speech is unavailable. Check the installed speech language or type instead.',
  };

  @override
  Widget build(BuildContext context) {
    final title = switch (_phase) {
      _Phase.starting => 'Checking microphone…',
      _Phase.listening => 'Listening…',
      _Phase.paused => 'Paused — keep speaking or review',
      _Phase.processing => 'Checking your words…',
      _Phase.failed =>
        _failure == 'unclear'
            ? 'No clear words'
            : _failure == 'language_missing'
            ? 'Language pack needed'
            : 'Microphone off',
    };
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final langLabel = spokenLanguageFor(_locale).displayShort;

    return Scaffold(
      backgroundColor: HoneyPot.teal,
      body: SafeArea(
        child: Stack(
          children: [
            const Positioned(
              top: 0,
              right: 0,
              child: ColoredBox(
                color: HoneyPot.vanilla,
                child: CustomPaint(size: Size.square(40), painter: PaperFold()),
              ),
            ),
            LayoutBuilder(
              builder: (context, size) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + keyboardInset),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (size.maxHeight - 40 - keyboardInset).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 20,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Text(
                            'Private · On-device',
                            style: HoneyPot.type(
                              15,
                              700,
                              color: HoneyPot.vanilla,
                            ),
                          ),
                          PaperButton(
                            langLabel,
                            key: const ValueKey('voice_language_chip'),
                            inverse: true,
                            horizontalPadding: 10,
                            trailing: true,
                            icon: const Icon(
                              Icons.keyboard_arrow_down,
                              size: 17,
                            ),
                            onPressed: _switchLanguage,
                          ),
                        ],
                      ),
                      Column(
                        spacing: 14,
                        children: [
                          if (_phase == _Phase.processing)
                            const MascotSummarizingBanner(
                              message: 'Checking your words…',
                              inverse: true,
                              showProgress: false,
                            )
                          else if (_phase == _Phase.listening)
                            MascotWidget(
                              state: MascotState.listening,
                              size: 112,
                              level: _level,
                              interactive: false,
                            )
                          else if (_phase == _Phase.failed)
                            MascotWidget(
                              state: _failure == 'unclear'
                                  ? MascotState.confused
                                  : MascotState.micMuted,
                              size: 104,
                              interactive: false,
                            )
                          else
                            const MascotWidget(
                              state: MascotState.boot,
                              size: 92,
                              interactive: false,
                            ),
                          if (_phase != _Phase.processing)
                            Semantics(
                              liveRegion: true,
                              header: true,
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(
                                  26,
                                  800,
                                  color: HoneyPot.vanilla,
                                ),
                              ),
                            ),
                          if (_combinedWords.isNotEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: HoneyPot.vanilla.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                _combinedWords,
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(
                                  16,
                                  600,
                                  color: HoneyPot.vanilla,
                                ),
                              ),
                            ),
                          if (_phase == _Phase.listening) ...[
                            if (MediaQuery.disableAnimationsOf(context))
                              const PlannerIcon(
                                'Mic',
                                size: 36,
                                color: HoneyPot.honey,
                              )
                            else
                              ValueListenableBuilder<double>(
                                valueListenable: _level,
                                builder: (_, level, _) => SizedBox(
                                  height: 68,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 10,
                                    children: [
                                      for (final height in [24, 48, 66, 38, 28])
                                        Container(
                                          width: 9,
                                          height: 8 + (height - 8) * level,
                                          decoration: BoxDecoration(
                                            color: HoneyPot.honey,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ValueListenableBuilder<int>(
                              valueListenable: _seconds,
                              builder: (_, s, _) => Text(
                                '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}',
                                style: HoneyPot.type(
                                  44,
                                  800,
                                  color: HoneyPot.vanilla,
                                ),
                              ),
                            ),
                          ],
                          Text(
                            _phase == _Phase.failed ? _message : 'Speech stays on this device. Kaamdown keeps no audio.',
                            textAlign: TextAlign.center,
                            style: HoneyPot.type(
                              15,
                              600,
                              color: HoneyPot.vanilla,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          if (_phase == _Phase.listening)
                            PaperButton(
                              'Stop listening',
                              mic: true,
                              icon: const Icon(Icons.stop),
                              onPressed: () {
                                setState(() => _phase = _Phase.processing);
                                _command('stop');
                              },
                            ),
                          if (_phase == _Phase.paused) ...[
                            PaperButton(
                              'Review words',
                              highlighted: true,
                              onPressed: _finishWithAccumulated,
                            ),
                            PaperButton(
                              'Continue speaking',
                              inverse: true,
                              onPressed: _start,
                            ),
                          ],
                          if (_phase == _Phase.failed) ...[
                            if (_failure == 'denied')
                              PaperButton(
                                'Open settings',
                                inverse: true,
                                onPressed: () => _command('settings'),
                              ),
                            if (_failure == 'language_missing' ||
                                _failure == 'language_unsupported')
                              PaperButton(
                                'Choose language pack',
                                inverse: true,
                                onPressed: _switchLanguage,
                              ),
                            PaperButton(
                              'Try again',
                              highlighted: true,
                              onPressed: _start,
                            ),
                          ],
                          PaperButton(
                            'Type instead',
                            inverse: true,
                            onPressed: () => _leave(widget.onType),
                          ),
                          PaperButton(
                            'Cancel',
                            inverse: true,
                            link: true,
                            onPressed: () => _leave(widget.onCancel),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
