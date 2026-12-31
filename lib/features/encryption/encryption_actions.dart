import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';

/// The name of the sheet about the encryption of the open chat, and of the
/// questions about it. They go away when the chat is with another nick.
const encryptionRoute = 'encryption';

void closeEncryption(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).popUntil((route) => route.settings.name != encryptionRoute);

typedef EncryptionChoice = ({String label, VoidCallback onPressed});

String isolated(String nick) => '\u2068${shownName(nick)}\u2069';

/// Whether private messages stay here until the reader has done something about
/// the keys.
bool isBlockedBy(KeysStatus keys) => switch (keys) {
  .unavailable || .lost || .damaged || .tooNew => true,
  .loading || .ready || .notSaved => false,
};

bool canStartAfter(EncryptionProblem reason) => switch (reason) {
  .sessionLost || .noResponse || .rejected || .unsupportedVersion => true,
  .unsupportedServer || .notSeeded || .keysUnavailable => false,
};

/// What the reader can do about the encryption of the chat with [nick], with
/// what helps most first.
List<EncryptionChoice> encryptionChoices(
  BuildContext context, {
  required String nick,
  required EncryptionState state,
  required String? theirNumber,
  required ValueChanged<Command> send,
}) {
  final l10n = L10n.of(context);
  void act(EncryptionAction action) =>
      send(CommandEncryption(nick: nick, action: action));
  EncryptionChoice choice(String label, EncryptionAction action) =>
      (label: label, onPressed: () => act(action));

  Future<void> end() async {
    final isSure = await confirmDestructive(
      context,
      title: l10n.encryptionEndTitle,
      message: l10n.encryptionEndAbout(isolated(nick)),
      action: l10n.encryptionEnd,
      name: encryptionRoute,
    );
    if (isSure) act(const EncryptionActionEnd());
  }

  final start = choice(l10n.encryptionStart, const EncryptionActionStart());
  final ending = (label: l10n.encryptionEnd, onPressed: () => unawaited(end()));
  return switch (state) {
    EncryptionStateNone() => [start],
    EncryptionStateNegotiating() => [
      (label: l10n.encryptionCancel, onPressed: ending.onPressed),
    ],
    EncryptionStateOfferReceived() => [
      if (theirNumber != null)
        choice(
          l10n.encryptionAccept,
          EncryptionActionAccept(safetyNumber: theirNumber),
        ),
      choice(l10n.encryptionDecline, const EncryptionActionReject()),
    ],
    EncryptionStateEstablished(:final verified, :final peerClosed) => [
      if (peerClosed)
        start
      else if (!verified && theirNumber != null)
        choice(
          l10n.encryptionMarkVerified,
          EncryptionActionMarkVerified(safetyNumber: theirNumber),
        ),
      ending,
    ],
    EncryptionStateKeyChanged() => [
      if (theirNumber != null)
        choice(
          l10n.encryptionAcceptKey,
          EncryptionActionTrustNewKey(safetyNumber: theirNumber),
        ),
      choice(l10n.encryptionKeepKey, const EncryptionActionReject()),
      ending,
    ],
    EncryptionStateStopped(:final reason) => [
      if (canStartAfter(reason)) start,
      ending,
    ],
  };
}

/// Makes a new identity once the reader knows what follows from it.
Future<void> makeNewKeys(
  BuildContext context,
  ValueChanged<Command> send,
) async {
  final l10n = L10n.of(context);
  final isSure = await confirmDestructive(
    context,
    title: l10n.encryptionNewKeysTitle,
    message: l10n.encryptionNewKeysAbout,
    action: l10n.encryptionNewKeys,
    name: encryptionRoute,
  );
  if (isSure) send(const CommandResetEncryptionIdentity());
}
