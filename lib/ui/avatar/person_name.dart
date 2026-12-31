import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

/// How the name of the person [id] looks everywhere: in the colour they
/// [chose], made readable on [surface].
TextStyle nameStyleOf(
  BuildContext context, {
  required String id,
  required String? chose,
  required Color surface,
}) => Theme.of(context).textTheme.titleMedium!.mono.copyWith(
  color: readableOn(
    chosenColor(chose) ??
        Color.lerp(
          ObbyColors.identityOf(id),
          ObbyColors.of(context).text,
          0.3,
        )!,
    surface,
  ),
);

/// What the server says of a person. Nobody can give it to themselves, unlike
/// a name.
class PersonBadges extends StatelessWidget {
  const new({
    required this.isBot,
    required this.isOperator,
    this.isVerified = false,
    super.key,
  });

  final bool isVerified;
  final bool isBot;
  final bool isOperator;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    Widget badge(IconData icon, String label) => Icon(
      icon,
      size: 16,
      color: ObbyColors.of(context).muted,
      semanticLabel: label,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (isVerified) badge(Icons.verified_outlined, l10n.chatVerified),
        if (isBot) badge(Icons.smart_toy_outlined, l10n.chatBot),
        if (isOperator) badge(Icons.shield_outlined, l10n.chatOperator),
      ],
    );
  }
}
