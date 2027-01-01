import 'package:material_ui/material_ui.dart';

import '../../features/today/models/today_task.dart';
import '../../features/today/widgets/task_cards.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../theme/honey_pot.dart';
import 'planner_tabs.dart';
import 'wind_up_menu.dart';

/// Shared header for Tasks and Shared primary tabs, with unconfigured previews.
class TabPreview extends StatelessWidget {
  const TabPreview({
    required this.tab,
    required this.next,
    this.onSearch,
    this.headerAction,
    this.controller,
    this.tasks = const [],
    this.personalContent,
    super.key,
  });
  final PlannerTab tab;
  final TodayTask? next;
  final VoidCallback? onSearch;
  final Widget? headerAction;
  final ScrollController? controller;
  final List<TodayTask> tasks;
  final Widget? personalContent;

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.heightOf(context) <= 580;
    return CustomScrollView(
      primary: false,
      controller: controller,
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            color: HoneyPot.teal,
            padding: EdgeInsets.fromLTRB(
              20,
              short ? 12 : 16,
              20,
              short ? 12 : 16,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 8,
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          tab.label,
                          style: HoneyPot.type(
                            26,
                            800,
                            color: HoneyPot.vanilla,
                            height: 1.2,
                            spacing: -.5,
                          ),
                        ),
                      ),
                      if (personalContent == null)
                        Text(
                          'Preview',
                          style: HoneyPot.type(13, 700, color: HoneyPot.honey),
                        ),
                    ],
                  ),
                ),
                ?headerAction,
                if (onSearch != null)
                  IconButton(
                    tooltip: 'Search tasks',
                    color: HoneyPot.vanilla,
                    onPressed: onSearch,
                    icon: const Icon(Icons.search),
                  ),
                WindUpMenu(
                  compact: true,
                  onHeader: true,
                  nextTitle: next?.title,
                  nextTime: next?.time?.format(context),
                ),
              ],
            ),
          ),
        ),
        if (personalContent != null)
          personalContent!
        else if (tab == PlannerTab.tasks) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text('Today', style: HoneyPot.type(18, 750)),
                  PaperButton(
                    'Add task',
                    icon: const PlannerIcon('Plus', size: 18),
                    onPressed: () => showUnavailable(context, 'Add task'),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            sliver: SliverToBoxAdapter(
              child: tasks.isEmpty
                  ? Container(
                      decoration: HoneyPot.groupedCard(context),
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No tasks for today. Enjoy the space.',
                        style: HoneyPot.type(
                          16,
                          500,
                          color: HoneyPot.mutedInk(context),
                        ),
                      ),
                    )
                  : Container(
                      decoration: HoneyPot.groupedCard(context),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < tasks.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: HoneyPot.dividerColor(context),
                              ),
                            CompactTaskRow(task: tasks[i], grouped: true),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        ] else
          const SliverToBoxAdapter(child: _SharedPreview()),
      ],
    );
  }
}

class _SharedPreview extends StatelessWidget {
  const _SharedPreview();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Container(
      decoration: HoneyPot.groupedCard(context),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            spacing: 12,
            children: [
              const PlannerIcon('UsersRound', size: 24),
              Expanded(
                child: Text(
                  'Shared family & team planning',
                  style: HoneyPot.type(18, 750),
                ),
              ),
            ],
          ),
          Text(
            'Sign in to create family groups or teams, respond to requests and share checklists.',
            style: HoneyPot.type(15, 500, color: HoneyPot.mutedInk(context)),
          ),
        ],
      ),
    ),
  );
}
