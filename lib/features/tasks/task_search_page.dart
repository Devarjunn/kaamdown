import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/writing_direction.dart';
import 'personal_schedule.dart';
import 'personal_tasks.dart';
import 'task_deadline.dart';

/// Owner-scoped in-memory personal task search.
/// Searches titles and notes across open, completed, and undated tasks.
class TaskSearchPage extends StatefulWidget {
  const TaskSearchPage({
    required this.schedule,
    required this.onOpenTask,
    this.onToggleTask,
    super.key,
  });

  final PersonalSchedule schedule;
  final ValueChanged<PersonalTask> onOpenTask;
  final ValueChanged<PersonalTask>? onToggleTask;

  @override
  State<TaskSearchPage> createState() => _TaskSearchPageState();
}

class _TaskSearchPageState extends State<TaskSearchPage> {
  final _queryController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _queryController.addListener(() {
      final next = _queryController.text;
      if (next != _query) {
        setState(() => _query = next);
      }
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<PersonalTask> _matches(List<PersonalTask> tasks) {
    final needle = _query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final hits = tasks.where((task) {
      if (task.title.toLowerCase().contains(needle)) return true;
      final notes = task.notes;
      if (notes != null && notes.toLowerCase().contains(needle)) return true;
      return false;
    }).toList();
    hits.sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      final ad = a.day;
      final bd = b.day;
      if (ad == null && bd == null) return b.createdAt.compareTo(a.createdAt);
      if (ad == null) return 1;
      if (bd == null) return -1;
      return ad.compareTo(bd);
    });
    return hits;
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _query.trim();
    return Scaffold(
      backgroundColor: HoneyPot.teal,
      body: SafeArea(
        child: ColoredBox(
          color: HoneyPot.surface(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: HoneyPot.teal,
                padding: const EdgeInsets.fromLTRB(12, 12, 16, 14),
                child: Row(
                  spacing: 6,
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      color: HoneyPot.vanilla,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('search_input'),
                        controller: _queryController,
                        autofocus: true,
                        textDirection: writingDirection(_query),
                        textInputAction: TextInputAction.search,
                        style: HoneyPot.type(
                          16,
                          600,
                          color: HoneyPot.ink(context),
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search titles and notes…',
                          hintStyle: HoneyPot.type(
                            16,
                            500,
                            color: HoneyPot.mutedInk(context),
                          ),
                          filled: true,
                          fillColor: HoneyPot.surface(context),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          prefixIcon: Icon(
                            Icons.search,
                            color: HoneyPot.mutedInk(context),
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: _queryController.clear,
                                  icon: Icon(
                                    Icons.close,
                                    color: HoneyPot.ink(context),
                                  ),
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.schedule,
                  builder: (context, _) {
                    final all = widget.schedule.tasks ?? const [];
                    if (trimmed.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 10,
                            children: [
                              Icon(
                                Icons.search,
                                size: 42,
                                color: HoneyPot.mutedInk(context),
                              ),
                              Text(
                                'Search your personal tasks',
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(18, 750),
                              ),
                              Text(
                                'Matches task titles and notes across open, completed and undated tasks. Stays on this device.',
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(
                                  14,
                                  500,
                                  color: HoneyPot.mutedInk(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final results = _matches(all);
                    if (results.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              Icon(
                                Icons.search_off,
                                size: 40,
                                color: HoneyPot.mutedInk(context),
                              ),
                              Text(
                                'No matching tasks',
                                style: HoneyPot.type(18, 750),
                              ),
                              Text(
                                'Try a different word or clear your search.',
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(
                                  14,
                                  500,
                                  color: HoneyPot.mutedInk(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                      itemCount: results.length + 1,
                      separatorBuilder: (_, index) => index == 0
                          ? const SizedBox(height: 10)
                          : Divider(
                              height: 1,
                              color: HoneyPot.dividerColor(context),
                            ),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Semantics(
                            liveRegion: true,
                            child: Text(
                              '${results.length} ${results.length == 1 ? 'result' : 'results'}',
                              style: HoneyPot.type(
                                14,
                                700,
                                color: HoneyPot.mutedInk(context),
                              ),
                            ),
                          );
                        }
                        final task = results[index - 1];
                        final meta = [
                          if (task.done)
                            'Done'
                          else if (task.day == null)
                            'No date'
                          else
                            dayLabel(task.day!),
                          if (!task.done && task.time != null)
                            task.time!.format(context),
                        ].join(' · ');
                        return Container(
                          decoration: BoxDecoration(
                            color: HoneyPot.groupSurface(context),
                            borderRadius: BorderRadius.vertical(
                              top: index == 1
                                  ? const Radius.circular(14)
                                  : Radius.zero,
                              bottom: index == results.length
                                  ? const Radius.circular(14)
                                  : Radius.zero,
                            ),
                          ),
                          child: InkWell(
                            onTap: () => widget.onOpenTask(task),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 10,
                                children: [
                                  if (widget.onToggleTask != null)
                                    SizedBox.square(
                                      dimension: 48,
                                      child: Checkbox(
                                        semanticLabel: task.title,
                                        value: task.done,
                                        activeColor: HoneyPot.honey,
                                        checkColor: HoneyPot.teal,
                                        side: BorderSide(
                                          color: HoneyPot.ink(context),
                                          width: 1.5,
                                        ),
                                        onChanged: (_) =>
                                            widget.onToggleTask!(task),
                                      ),
                                    ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 3,
                                        children: [
                                          Text(
                                            task.title,
                                            textDirection: task.direction,
                                            style: HoneyPot.type(16, 650)
                                                .copyWith(
                                                  decoration: task.done
                                                      ? TextDecoration
                                                            .lineThrough
                                                      : null,
                                                ),
                                          ),
                                          if (meta.isNotEmpty)
                                            Text(
                                              meta,
                                              style: HoneyPot.type(
                                                13,
                                                500,
                                                color: HoneyPot.mutedInk(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          if (task.notes != null &&
                                              task.notes!.trim().isNotEmpty)
                                            Text(
                                              task.notes!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              textDirection: writingDirection(
                                                task.notes!,
                                              ),
                                              style: HoneyPot.type(
                                                14,
                                                500,
                                                color: HoneyPot.mutedInk(
                                                  context,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
