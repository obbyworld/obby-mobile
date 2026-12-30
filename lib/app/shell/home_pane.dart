import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Beside the servers while none of them is open.
class HomePane extends StatelessWidget {
  const new({required this.strips, super.key});

  final List<Widget> strips;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Material(
      color: ObbyColors.of(context).pane,
      child: SafeArea(
        left: false,
        right: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: [
            ...strips,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.homeDiscover,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
