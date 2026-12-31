import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';

/// Shows how the chat with [nick] is encrypted and what can be done about it.
void showEncryptionSheet(BuildContext context, Session session, String nick) {
  final target = session.targetOf(nick);
  unawaited(
    showObbySheet<void>(
      context,
      child: ListenableBuilder(
        listenable: Listenable.merge([target, session.keys, session.state]),
        builder: (context, _) => EncryptionDetails(
          target.value?.encryption ?? const EncryptionStateNone(),
          keys: session.keys.value,
          nick: target.value?.name ?? nick,
          theirNumber: target.value?.safetyNumber,
          send: session.state.value.phase == .registered ? session.send : null,
        ),
      ),
    ),
  );
}

class EncryptionDetails extends StatelessWidget {
  const new(
    this.state, {
    required this.keys,
    required this.nick,
    required this.theirNumber,
    required this.send,
    super.key,
  });

  final EncryptionState state;
  final KeysStatus keys;
  final String nick;

  /// The safety number of the key [state] is about.
  final String? theirNumber;

  /// Null while there is no connection.
  final ValueChanged<Command>? send;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final choices = isBlockedBy(keys)
        ? const <EncryptionChoice>[]
        : encryptionChoices(
            context,
            nick: nick,
            state: state,
            theirNumber: theirNumber,
            send: send ?? (_) {},
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              encryptionLabel(state, keys, nick, l10n),
              style: text.titleLarge,
            ),
          ),
          Text(l10n.encryptionAbout(isolated(nick))),
          Text(l10n.encryptionVisible, style: text.bodySmall),
          Column(
            crossAxisAlignment: .stretch,
            children: [
              for (final (index, (:label, :onPressed)) in choices.indexed)
                _buildChoice(
                  label,
                  send == null ? null : onPressed,
                  isAdvised: index == 0 && _isAdvised,
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Whether the first choice is what we would do. It never leads away from
  /// encryption, nor past the comparison of a new key.
  bool get _isAdvised => switch (state) {
    EncryptionStateNone() ||
    EncryptionStateOfferReceived() ||
    EncryptionStateEstablished(peerClosed: true) => true,
    EncryptionStateStopped(:final reason) => canStartAfter(reason),
    EncryptionStateNegotiating() ||
    EncryptionStateEstablished() ||
    EncryptionStateKeyChanged() => false,
  };

  Widget _buildChoice(
    String label,
    VoidCallback? onPressed, {
    required bool isAdvised,
  }) => isAdvised
      ? FilledButton(onPressed: onPressed, child: Text(label))
      : TextButton(onPressed: onPressed, child: Text(label));
}
