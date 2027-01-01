import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';
import '../../shared/writing_direction.dart';
import '../mascot/mascot_boot_screen.dart';
import '../settings/device_profile.dart';
import '../settings/language_examples.dart';
import '../tasks/personal_tasks.dart';
import '../tasks/task_review.dart';
import 'draft_card.dart';
import 'review_note.dart';
import 'voice_input.dart';

class CapturePage extends StatefulWidget {
  const CapturePage({
    this.checks,
    required this.source,
    required this.tasks,
    this.restore,
    super.key,
  });
  final CaptureSource source;
  final PersonalTasks tasks;
  final TaskReview? checks;
  final ReviewNote? restore;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  late final _words = TextEditingController(text: widget.restore?.words);
  late final _drafts = [...?widget.restore?.drafts];
  late bool _reviewing = widget.restore != null;
  late bool _voice = widget.source == CaptureSource.voice && !_reviewing;
  final _scroll = ScrollController();
  int? _editing;
  String? _message;
  bool _saving = false, _retry = false, _prompt = false;

  @override
  void dispose() {
    _words.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _confirm(
    String question,
    String body,
    String action,
    String keep,
  ) async {
    if (_prompt || _saving) return false;
    _prompt = true;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(question),
        content: Text(body),
        actions: [
          PaperButton(keep, onPressed: () => Navigator.pop(context, false)),
          PaperButton(action, onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    _prompt = false;
    return approved == true && mounted;
  }

  Future<void> _exit() async {
    if (_saving || _prompt) return;
    if ((_reviewing || _words.text.trim().isNotEmpty) &&
        !await _confirm(
          'Discard your edits?',
          'Your changes haven’t been saved.',
          'Discard',
          'Keep editing',
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  void _check(String words) {
    if (!mounted || _saving) return;
    FocusScope.of(context).unfocus();
    final list = kDebugMode
        ? previewDrafts(
            words,
            calendarDay(DateTime.now()),
            language: ProfileScope.of(context)?.language ?? 'English',
          )
        : [
            for (final line in words.split('\n'))
              if (line.trim().isNotEmpty) ReviewDraft(line.trim()),
          ];
    setState(() {
      _voice = false;
      if (_words.text != words) _words.text = words;
      if (list.isEmpty) {
        _source = CaptureSource.text;
        _message = 'No clear tasks. Try adding a few words.';
        return;
      }
      _drafts
        ..clear()
        ..addAll(list);
      _message = null;
      _reviewing = true;
      _retry = false;
    });
  }

  Future<void> _restart(bool voice) async {
    if (!await _confirm(
      voice ? 'Record again?' : 'Edit original?',
      'This will replace the drafts on this screen.',
      'Continue',
      'Keep editing',
    )) {
      return;
    }
    setState(() {
      _reviewing = false;
      _voice = voice;
      _drafts.clear();
      if (voice) _words.clear();
      _message = null;
      _retry = false;
    });
  }

  void _update(VoidCallback change) => setState(() {
    change();
    _message = null;
    _retry = false;
  });

  String? get _reason {
    if (_editing != null) return 'Finish the open edit first.';
    if (_drafts.isEmpty) return 'Add a task or start again.';
    for (final draft in _drafts) {
      if (draft.problem != null) return draft.problem;
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || _prompt) return;
    if (_reason != null) {
      setState(() => _message = _reason);
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final review = ReviewNote(
        _source,
        _words.text,
        List.unmodifiable(_drafts),
      );
      final entries = review.drafts.map((item) {
        final draft = item.toTask();
        return (
          draft: draft,
          reminder: item.remind
              ? (item.reminderConfig ?? ReminderConfig(at: draft.instant!))
                    .copyWith(at: draft.instant!)
              : null,
        );
      }).toList();
      final checks = widget.checks ?? TaskReview(() => const [], null);
      if (!await checks.approve(context, entries) || !mounted) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      final rows = await widget.tasks.addReviewed(
        entries.map((entry) => entry.draft).toList(),
        review.source,
      );
      if (mounted) Navigator.pop(context, ReviewedSave(review, rows));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _retry = true;
        _message = error is UncertainSave ? UncertainSave.message : 'Save not confirmed. Your drafts are still here. If the connection dropped, check for duplicates before retrying.';
      });
    }
  }

  late CaptureSource _source = widget.source;

  @override
  Widget build(BuildContext context) {
    return PopScope<ReviewedSave>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _exit();
      },
      child: _voice
          ? VoiceInput(
              onWords: _check,
              onCancel: _exit,
              onType: () => setState(() {
                _voice = false;
                _source = CaptureSource.text;
              }),
            )
          : _reviewing
          ? _review()
          : _typing(),
    );
  }

  Widget _typing() => PaperPage(
    'Type your note',
    'Private · Only you',
    children: [
      PaperField(
        'Your words',
        _words,
        lines: 7,
        enabled: true,
        autoDirection: true,
      ),
      Text(
        kDebugMode
            ? 'Use one line per task. This development preview uses simple local rules. You can check every task before saving.'
            : 'Use one line per task. Review the wording and add any deadlines before saving.',
        style: HoneyPot.type(16, 650),
      ),
      if (_message != null) Semantics(liveRegion: true, child: Text(_message!)),
      PaperButton(
        'Check your tasks',
        mic: true,
        onPressed: () => _check(_words.text),
      ),
      PaperButton('Cancel', link: true, onPressed: _exit),
    ],
  );

  Future<void> _remove(int index) async {
    if (await _confirm(
      'Remove this draft?',
      '“${_drafts[index].title}” won’t be saved.',
      'Remove',
      'Keep task',
    )) {
      _update(() => _drafts.removeAt(index));
    }
  }

  Widget _review() {
    final count = _drafts.length;
    final reason = _reason;
    final voice = _source == CaptureSource.voice;
    return Scaffold(
      backgroundColor: HoneyPot.teal,
      body: SafeArea(
        child: Material(
          color: HoneyPot.surface(context),
          child: AbsorbPointer(
            absorbing: _saving,
            child: ListView.builder(
              controller: _scroll,
              itemCount: count + 2,
              itemBuilder: (context, index) {
                if (index == 0) return _header(voice);
                if (index == count + 1) return _actions(count, voice, reason);
                return _card(index - 1);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool voice) {
    final count = _drafts.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: HoneyPot.teal,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                'Private · Only you',
                style: HoneyPot.type(
                  13,
                  600,
                  color: HoneyPot.vanilla.withValues(alpha: 0.90),
                ),
              ),
              Semantics(
                header: true,
                child: Text(
                  count == 1 ? 'Review 1 task' : 'Review $count tasks',
                  style: HoneyPot.type(26, 800, color: HoneyPot.vanilla),
                ),
              ),
              Text(
                kDebugMode
                    ? 'Development preview · Local draft suggestions'
                    : 'Only confirmed tasks will be saved.',
                style: HoneyPot.type(14, 650, color: HoneyPot.honey),
              ),
              if (ProfileScope.of(context) case final profile?
                  when kDebugMode &&
                      (profile.language != 'English' ||
                          exampleNotes.contains(_words.text.trim())))
                Text(
                  exampleNotes.contains(_words.text.trim())
                      ? 'Prepared example · ${profile.language}'
                      : 'Preferred · ${profile.language}. Original wording kept.',
                  style: HoneyPot.type(14, 650, color: HoneyPot.vanilla),
                ),
            ],
          ),
        ),
        ExpansionTile(
          leading: Icon(voice ? Icons.mic_none : Icons.notes),
          title: const Text('Original words'),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            SelectableText(
              _words.text,
              textDirection: writingDirection(_words.text),
            ),
          ],
        ),
      ],
    );
  }

  Widget _actions(int count, bool voice, String? reason) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (!_saving && _editing == null) ...[
          PaperButton(
            'Add a draft',
            onPressed: () => _update(() {
              _editing = count;
              _drafts.add(const ReviewDraft(''));
            }),
          ),
          if (voice)
            PaperButton(
              'Record again',
              link: true,
              onPressed: () => _restart(true),
            ),
          PaperButton(
            'Edit original',
            link: true,
            onPressed: () => _restart(false),
          ),
        ],
        if (_message != null || reason != null)
          Semantics(
            liveRegion: true,
            child: Text(_message ?? reason!, style: HoneyPot.type(16, 700)),
          ),
        if (_saving)
          const MascotSummarizingBanner(message: 'Saving tasks…')
        else ...[
          if (reason == null)
            PaperButton(
              _retry ? 'Retry' : 'Save $count ${count == 1 ? 'task' : 'tasks'}',
              mic: true,
              onPressed: _save,
            ),
          PaperButton('Cancel review', onPressed: _exit),
        ],
      ],
    ),
  );

  Widget _card(int i) {
    final editing = _editing == i;
    final locked = _editing != null && !editing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: ExcludeFocus(
        excluding: locked || _saving,
        child: IgnorePointer(
          ignoring: locked,
          child: DraftCard(
            draft: _drafts[i],
            editing: editing,
            onRemove: () => _remove(i),
            onEdit: (open) => _update(() {
              if (!open && _drafts[i].title.isEmpty) {
                _drafts.removeAt(i);
              }
              _editing = open ? i : null;
            }),
            onChange: (draft) => _update(() {
              _drafts[i] = draft;
              _editing = null;
            }),
          ),
        ),
      ),
    );
  }
}
