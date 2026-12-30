import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Asks whether the saved chats of a server go along when it becomes [to].
/// It is false when there is nothing to ask, and null when the reader wants to
/// go back.
Future<bool?> askToMoveHistory(
  BuildContext context,
  String server,
  NetworkKey to, {
  required ValueStore values,
  required HistoryReader history,
}) async {
  final from = networkOf(values, server);
  final canMove = await canTakeHistory(
    server,
    to,
    values: values,
    history: history,
  );
  if (!canMove) return false;
  if (!context.mounted) return null;
  final place = from.login == to.login ? from.address : from.login;
  return await showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = L10n.of(context);
      return AlertDialog(
        scrollable: true,
        title: Text(l10n.historyAskMove),
        content: Text(l10n.historyAskMoveHelp(shownName(place))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.historyLeave),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.historyMove),
          ),
        ],
      );
    },
  );
}
