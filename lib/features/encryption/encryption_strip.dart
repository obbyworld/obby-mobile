import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';

/// Asks for a decision about the encryption of the chat with [nick]. It is
/// empty while there is none to take.
class EncryptionStrip extends StatelessWidget {
  const new(
    this.state, {
    required this.keys,
    required this.nick,
    required this.theirNumber,
    required this.send,
    required this.onVerify,
    this.onTryAgain,
    this.onGiveUp,
    super.key,
  });

  final EncryptionState state;
  final KeysStatus keys;
  final String nick;

  /// The safety number of the key [state] is about.
  final String? theirNumber;
  final ValueChanged<Command> send;
  final VoidCallback onVerify;

  /// Asks once more for what the disk refused in this chat, or null.
  final VoidCallback? onTryAgain;

  /// Leaves the chat as it is instead.
  final VoidCallback? onGiveUp;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Column(
      children: [
        ?keys.isBlocking
            ? _buildKeys(context, l10n)
            : _buildState(context, l10n),
        if (onTryAgain != null)
          ActionStrip(
            l10n.encryptionKeysRefused,
            action: l10n.startTryAgain,
            onAction: onTryAgain,
            onDismiss: onGiveUp,
          )
        else if (keys == .notSaved)
          ActionStrip(l10n.encryptionKeysNotSaved),
      ],
    );
  }

  Widget? _buildKeys(BuildContext context, L10n l10n) => switch (keys) {
    .unavailable => ActionStrip(l10n.encryptionKeysUnreadable),
    .tooNew => ActionStrip(l10n.encryptionKeysTooNew),
    .lost || .damaged => ActionStrip(
      l10n.encryptionKeysLost,
      action: l10n.encryptionNewKeys,
      onAction: () => unawaited(makeNewKeys(context, send)),
    ),
    .loading || .ready || .notSaved => null,
  };

  Widget? _buildState(BuildContext context, L10n l10n) {
    final text = _textOf(state, l10n);
    if (text == null) return null;
    final choices = state is EncryptionStateKeyChanged
        // Nobody accepts a new key without a look at it.
        ? [(label: l10n.encryptionVerify, onPressed: onVerify)]
        : encryptionChoices(
            context,
            nick: nick,
            state: state,
            theirNumber: theirNumber,
            send: send,
          );
    final other = choices.elementAtOrNull(1);
    return ActionStrip(
      text,
      action: choices.first.label,
      onAction: choices.first.onPressed,
      other: other?.label,
      onOther: other?.onPressed,
    );
  }

  /// Null when there is nothing to decide.
  String? _textOf(EncryptionState state, L10n l10n) {
    final name = isolated(nick);
    return switch (state) {
      EncryptionStateNone() ||
      EncryptionStateEstablished(peerClosed: false) => null,
      EncryptionStateNegotiating() => l10n.encryptionAsking(name),
      EncryptionStateOfferReceived() =>
        '${l10n.encryptionOffered(name)}\n${l10n.encryptionNotYet}',
      EncryptionStateEstablished() => l10n.encryptionEndedByThem(name),
      EncryptionStateKeyChanged() => l10n.encryptionKeyChangedBy(name),
      EncryptionStateStopped(:final reason) => switch (reason) {
        // The next message encrypts the chat again.
        .sessionLost => null,
        .noResponse => l10n.encryptionNoAnswer(name),
        .rejected => l10n.encryptionDeclined(name),
        .unsupportedVersion => l10n.encryptionOtherVersion(name),
        .unsupportedServer => l10n.encryptionNotCarried,
        .notSeeded => l10n.encryptionUnavailable,
        .keysUnavailable => l10n.encryptionKeysUnreadable,
      },
    };
  }
}
