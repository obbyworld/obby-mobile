import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Says on one line how far a private chat is encrypted.
String encryptionLabel(
  EncryptionState state,
  KeysStatus keys,
  String nick,
  L10n l10n,
) => isBlockedBy(keys)
    ? l10n.encryptionKeysUnusable
    : switch (state) {
        EncryptionStateNone() => l10n.chatNotEncrypted,
        EncryptionStateNegotiating() => l10n.encryptionAsking(isolated(nick)),
        EncryptionStateOfferReceived() => l10n.encryptionOffered(
          isolated(nick),
        ),
        EncryptionStateEstablished(peerClosed: true) =>
          l10n.encryptionEndedByThem(isolated(nick)),
        EncryptionStateEstablished(verified: true) => l10n.encryptionVerified,
        EncryptionStateEstablished() => l10n.encryptionUnverified,
        EncryptionStateKeyChanged() => l10n.encryptionKeyChanged,
        EncryptionStateStopped() => l10n.encryptionStopped,
      };

/// The one sign of how far a private chat is encrypted. It opens what can be
/// done about it.
class EncryptionLock extends StatelessWidget {
  const new(
    this.state, {
    required this.keys,
    required this.nick,
    required this.onPressed,
    super.key,
  });

  final EncryptionState state;
  final KeysStatus keys;
  final String nick;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ObbyColors(:muted, :accent, :ok, :danger) = ObbyColors.of(context);
    // The colour repeats what the shape says.
    final (icon, color) = isBlockedBy(keys)
        ? (Icons.key_off_rounded, danger)
        : switch (state) {
            EncryptionStateNone() => (Icons.lock_open_rounded, muted),
            EncryptionStateNegotiating() => (Icons.lock_clock_outlined, muted),
            EncryptionStateOfferReceived() => (
              Icons.lock_person_outlined,
              accent,
            ),
            EncryptionStateEstablished(peerClosed: true) => (
              Icons.lock_reset_rounded,
              danger,
            ),
            EncryptionStateEstablished(verified: true) => (
              Icons.verified_user_rounded,
              ok,
            ),
            EncryptionStateEstablished() => (Icons.lock_rounded, ok),
            EncryptionStateKeyChanged() => (Icons.gpp_maybe_rounded, danger),
            EncryptionStateStopped() => (Icons.no_encryption_outlined, danger),
          };
    return IconButton(
      tooltip: encryptionLabel(state, keys, nick, L10n.of(context)),
      color: color,
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}
