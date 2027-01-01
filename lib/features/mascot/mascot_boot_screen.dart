import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import 'mascot_art.dart';
import 'mascot_widget.dart';
import 'startup_logo.dart';

/// Animated Kaamdown startup/loading screen featuring the hanging monkey logo
/// (`../svg/kaamdown_startup_logo.svg`) on a warm cream (#FAF6EE) canvas.
class MascotBootScreen extends StatelessWidget {
  const MascotBootScreen({
    required this.title,
    required this.subtitle,
    this.message = 'Waking up Kaamdown…',
    this.showProgress = true,
    this.progress,
    this.offline = false,
    this.onRetry,
    this.retryLabel = 'Try again',
    this.onSignOut,
    this.signOutLabel = 'Sign out',
    super.key,
  });

  final String title;
  final String subtitle;
  final String message;
  final bool showProgress;
  final double? progress;
  final bool offline;
  final VoidCallback? onRetry;
  final String retryLabel;
  final VoidCallback? onSignOut;
  final String signOutLabel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KaamdownStartupLogo.warmCream,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final logoWidth = (constraints.maxWidth * 0.68).clamp(180.0, 280.0);
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 28,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 14,
                      children: [
                        if (offline)
                          const MascotWidget(
                            state: MascotState.offline,
                            size: 108,
                            interactive: false,
                          )
                        else
                          KaamdownStartupLogo(
                            width: logoWidth,
                            progress: showProgress ? progress : 1.0,
                            backgroundColor: KaamdownStartupLogo.warmCream,
                            semanticLabel: 'Kaamdown — $message',
                          ),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            textAlign: TextAlign.center,
                            style: HoneyPot.type(16, 750, color: MascotArt.ink),
                          ),
                        ),
                        if (onRetry != null || onSignOut != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                if (onRetry != null)
                                  PaperButton(
                                    retryLabel,
                                    highlighted: true,
                                    onPressed: onRetry!,
                                  ),
                                if (onSignOut != null)
                                  PaperButton(
                                    signOutLabel,
                                    onPressed: onSignOut!,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Compact hovering mascot shown above processing/saving/refresh indicators.
class MascotSummarizingBanner extends StatelessWidget {
  const MascotSummarizingBanner({
    this.message = 'Checking your words…',
    this.inverse = false,
    this.showProgress = true,
    super.key,
  });

  final String message;
  final bool inverse;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final color = inverse ? HoneyPot.vanilla : HoneyPot.ink(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        const MascotWidget(
          state: MascotState.summarizing,
          size: 76,
          interactive: false,
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: HoneyPot.type(15, 750, color: color),
          ),
        ),
        if (showProgress)
          SizedBox(
            width: 180,
            child: LinearProgressIndicator(
              semanticsLabel: message,
              color: inverse ? HoneyPot.honey : null,
            ),
          ),
      ],
    );
  }
}
