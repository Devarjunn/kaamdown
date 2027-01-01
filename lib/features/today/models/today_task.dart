import 'package:material_ui/material_ui.dart';

import '../../../shared/writing_direction.dart';

/// Display data shared by the preview and signed-in planner.
class TodayTask {
  const TodayTask(this.title, {this.time, this.done = false, this.team});
  final String title;
  final TimeOfDay? time;
  final bool done;
  final String? team;

  TextDirection get direction => writingDirection(title);

  static int byTime(TodayTask a, TodayTask b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    if (a.time == null) return b.time == null ? 0 : 1;
    if (b.time == null) return -1;
    return a.time!.compareTo(b.time!);
  }
}
