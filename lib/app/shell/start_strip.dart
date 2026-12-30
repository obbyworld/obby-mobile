import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';

/// What went wrong when the app opened its files.
class StartStrip extends StatelessWidget {
  const new(this.startup, this.problem, {super.key});

  final Startup startup;
  final StartProblem problem;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return switch (problem) {
      StartProblem.failed => ActionStrip(
        l10n.startFailed,
        action: l10n.startTryAgain,
        onAction: () => unawaited(startup.run()),
      ),
      StartProblem.settingsDamaged => ActionStrip(
        l10n.startSettingsDamaged,
        onDismiss: startup.dismissProblem,
      ),
      StartProblem.historyDamaged => ActionStrip(
        l10n.startHistoryDamaged,
        onDismiss: startup.dismissProblem,
      ),
      StartProblem.historyTooNew => ActionStrip(l10n.startHistoryTooNew),
    };
  }
}
