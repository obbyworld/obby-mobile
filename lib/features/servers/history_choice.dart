import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';

/// Asks once whether the saved chats of a server go along, with those of its
/// networks when it is a bouncer. [change] says where a server will be.
///
/// Gives back where the chats of each server that takes them are now, and null
/// when the reader wants to go back.
Future<Map<String, NetworkKey>?> askToMoveHistory(
  BuildContext context,
  String server,
  NetworkKey Function(NetworkKey from) change, {
  required ValueStore values,
  required HistoryReader history,
}) async {
  final from = networkOf(values, server);
  final to = change(from);
  if (from == to) return const {};
  final moves = <String, NetworkKey>{};
  var hasOthers = false;
  for (final server in [server, ...networksOf(values, server)]) {
    final from = networkOf(values, server);
    if (!await hasHistory(from, history)) continue;
    final to = change(from);
    if (await canTakeHistory(server, to, values: values, history: history)) {
      moves[server] = from;
    } else {
      hasOthers = hasOthers || await hasHistory(to, history);
    }
  }
  if (moves.isEmpty && !hasOthers) return moves;
  if (!context.mounted) return null;
  final l10n = L10n.of(context);
  String place(NetworkKey network) =>
      shownName(from.login == to.login ? network.address : network.login);
  final answer = await (moves.isEmpty
      ? askEither(
          context,
          title: l10n.historyOther(place(to)),
          message: l10n.historyOtherHelp(place(from)),
          no: l10n.cancel,
          yes: l10n.historyContinue,
        )
      : askEither(
          context,
          title: l10n.historyAskMove,
          message: l10n.historyAskMoveHelp(place(from)),
          no: l10n.historyLeave,
          yes: l10n.historyMove,
        ));
  return switch (answer) {
    null => null,
    false when moves.isEmpty => null,
    false => const {},
    true => moves,
  };
}
