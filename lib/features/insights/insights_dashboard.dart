import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/planner_art.dart';
import '../tasks/personal_tasks.dart';
import 'insight_totals.dart';

/// Standalone page opened from the wind-up Menu (UI-02 / UI-08).
class InsightsPage extends StatelessWidget {
  const InsightsPage({required this.tasks, required this.today, super.key});
  final List<PersonalTask> tasks;
  final String today;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: HoneyPot.teal,
    body: SafeArea(
      child: ColoredBox(
        color: HoneyPot.surface(context),
        child: CustomScrollView(
          primary: false,
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                color: HoneyPot.teal,
                padding: const EdgeInsets.fromLTRB(12, 12, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          color: HoneyPot.vanilla,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Insights',
                              style: HoneyPot.type(
                                24,
                                800,
                                color: HoneyPot.vanilla,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            InsightsDashboard(tasks: tasks, today: today),
          ],
        ),
      ),
    ),
  );
}

class InsightsDashboard extends StatefulWidget {
  const InsightsDashboard({
    required this.tasks,
    required this.today,
    super.key,
  });

  final List<PersonalTask> tasks;
  final String today;

  @override
  State<InsightsDashboard> createState() => _InsightsDashboardState();
}

class _InsightsDashboardState extends State<InsightsDashboard> {
  InsightPeriod _period = InsightPeriod.week;

  @override
  Widget build(BuildContext context) {
    final totals = InsightTotals.forPeriod(widget.tasks, _period, widget.today);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            Semantics(
              header: true,
              child: Text('Your progress', style: HoneyPot.type(22, 800)),
            ),
            Semantics(
              container: true,
              label: 'Insights period',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final period in InsightPeriod.values)
                    Semantics(
                      selected: _period == period,
                      child: PaperButton(
                        period.label,
                        highlighted: _period == period,
                        subtle: _period != period,
                        horizontalPadding: MediaQuery.widthOf(context) <= 370
                            ? 12
                            : 14,
                        icon: _period == period
                            ? const PlannerIcon('Check', size: 17)
                            : null,
                        onPressed: () {
                          if (_period != period) {
                            setState(() => _period = period);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
            _Summary(period: _period, totals: totals),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.period, required this.totals});
  final InsightPeriod period;
  final InsightTotals totals;

  String get explanation {
    if (totals.created == 0) {
      return switch (period) {
        InsightPeriod.week => 'No personal tasks created in the last 7 days.',
        InsightPeriod.month => 'No personal tasks created in the last 30 days.',
        InsightPeriod.all =>
          'Your first task will appear here when you’re ready.',
      };
    }
    final open = totals.created - totals.completed;
    final base =
        '${totals.completed} of ${totals.created} tasks created during this period are complete.';
    if (period == InsightPeriod.week && totals.previousCompleted > 0) {
      final prev = totals.previousCompleted;
      final word = totals.completed > prev ? 'up from' : 'compared with';
      return '$base ($word $prev from the previous 7 days.)';
    }
    if (open == 0) {
      return '$base Everything from this period is done.';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final percent = '${totals.percent}%';
    final open = totals.created - totals.completed;
    return Container(
      decoration: HoneyPot.groupedCard(context, radius: HoneyPot.cardRadius),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 18,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        percent,
                        style: HoneyPot.type(
                          44,
                          800,
                          height: 1.05,
                          spacing: -1.0,
                        ),
                      ),
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        explanation,
                        style: HoneyPot.type(
                          15,
                          500,
                          color: HoneyPot.mutedInk(context),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!HoneyPot.largeText(context)) ...[
                const SizedBox(width: 12),
                const Sparrow(size: 46),
              ],
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LinearProgressIndicator(
              value: totals.fraction,
              minHeight: 12,
              backgroundColor: HoneyPot.ink(context).withValues(alpha: 0.10),
              color: HoneyPot.honey,
              semanticsLabel: 'Tasks completed',
              semanticsValue: percent,
            ),
          ),
          Divider(height: 1, color: HoneyPot.dividerColor(context)),
          _MetricRow(label: 'Open', value: '$open'),
          _MetricRow(label: 'Completed', value: '${totals.completed}'),
          Text(
            'Counts show current completion status for personal tasks grouped by creation date.',
            style: HoneyPot.type(13, 500, color: HoneyPot.mutedInk(context)),
          ),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    spacing: 12,
    children: [
      Expanded(child: Text(label, style: HoneyPot.type(16, 600))),
      Text(value, style: HoneyPot.type(18, 750)),
    ],
  );
}
