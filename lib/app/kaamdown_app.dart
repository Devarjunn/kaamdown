import 'package:material_ui/material_ui.dart';

import '../features/settings/device_profile.dart';
import 'navigation/planner_shell.dart';
import 'theme/honey_pot.dart';

class KaamdownApp extends StatelessWidget {
  const KaamdownApp({
    this.home = const PlannerShell(),
    this.restoring = false,
    super.key,
  });
  final Widget home;
  final bool restoring;

  @override
  Widget build(BuildContext context) {
    final profile = ProfileScope.of(context);
    final waiting =
        restoring ||
        (profile != null && !profile.ready && profile.warning == null);
    return MaterialApp(
      title: 'Kaamdown',
      debugShowCheckedModeBanner: false,
      theme: HoneyPot.theme,
      darkTheme: HoneyPot.darkTheme,
      themeMode: waiting
          ? ThemeMode.dark
          : profile?.themeMode ?? ThemeMode.system,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        if (profile == null) return child!;
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || profile.reduced,
            textScaler: profile.large && media.textScaler.scale(16) < 32
                ? const TextScaler.linear(2)
                : media.textScaler,
          ),
          child: child!,
        );
      },
      home: home,
    );
  }
}
