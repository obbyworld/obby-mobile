import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Asks before something that cannot be undone. [action] is the verb on the
/// button, and anything but a tap on it means no.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String action,
  String? message,
  String? name,
}) async =>
    await askEither(
      context,
      title: title,
      message: message,
      no: L10n.of(context).cancel,
      yes: action,
      isDestructive: true,
      name: name,
    ) ??
    false;

/// Asks before what the reader typed is lost.
Future<bool> askToDiscard(BuildContext context) {
  final l10n = L10n.of(context);
  return confirmDestructive(
    context,
    title: l10n.profileDiscardTitle,
    action: l10n.profileDiscard,
  );
}

/// Asks a question with two answers, and gives back null when the reader goes
/// back. It goes away together with the sheet that asks, by the same name,
/// unless it has a [name] of its own.
Future<bool?> askEither(
  BuildContext context, {
  required String title,
  required String no,
  required String yes,
  String? message,
  bool isDestructive = false,
  String? name,
}) => showDialog<bool>(
  context: context,
  routeSettings: RouteSettings(
    name: name ?? ModalRoute.of(context)?.settings.name,
  ),
  builder: (context) {
    final colors = ObbyColors.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(no),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                  foregroundColor: colors.onAccent,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes),
        ),
      ],
    );
  },
);
