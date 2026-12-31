import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows how the chat with [nick] is encrypted and what can be done about it.
void showEncryptionSheet(BuildContext context, Session session, String nick) {
  final target = session.targetOf(nick);
  unawaited(
    showObbySheet<void>(
      context,
      child: ListenableBuilder(
        listenable: Listenable.merge([target, session.keys, session.state]),
        builder: (context, _) => FutureBuilder(
          future: session.safetyNumber(),
          builder: (context, ours) => EncryptionDetails(
            target.value?.encryption ?? const EncryptionStateNone(),
            keys: session.keys.value,
            nick: target.value?.name ?? nick,
            theirNumber: target.value?.safetyNumber,
            ourNumber: ours.data,
            send: session.state.value.phase == .registered
                ? session.send
                : null,
          ),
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
    required this.ourNumber,
    required this.send,
    super.key,
  });

  final EncryptionState state;
  final KeysStatus keys;
  final String nick;

  /// The safety number of the key [state] is about.
  final String? theirNumber;

  /// Null before our first encrypted chat.
  final String? ourNumber;

  /// Null while there is no connection.
  final ValueChanged<Command>? send;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final name = isolated(nick);
    final numbers = _numbers(l10n);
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
          Text(switch (state) {
            EncryptionStateEstablished(verified: false, peerClosed: false) =>
              l10n.encryptionCompare,
            EncryptionStateKeyChanged() => l10n.encryptionKeyChangedAbout(name),
            EncryptionStateNone() ||
            EncryptionStateNegotiating() ||
            EncryptionStateOfferReceived() ||
            EncryptionStateEstablished() ||
            EncryptionStateStopped() => l10n.encryptionAbout(name),
          }),
          for (final (label, number) in numbers)
            if (number != null) _Fingerprint(label, number),
          if (numbers.isNotEmpty && theirNumber != null && ourNumber != null)
            Text(l10n.encryptionProof, style: text.bodySmall),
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

  /// What two people read to each other.
  List<(String, String?)> _numbers(L10n l10n) {
    final name = isolated(nick);
    return switch (state) {
      EncryptionStateNone() || EncryptionStateNegotiating() => const [],
      EncryptionStateOfferReceived() ||
      EncryptionStateEstablished() ||
      EncryptionStateStopped() => [
        (l10n.encryptionFingerprintTheirs(name), theirNumber),
        (l10n.encryptionFingerprintYours, ourNumber),
      ],
      EncryptionStateKeyChanged(:final previousSafetyNumber) => [
        (l10n.encryptionFingerprintNew(name), theirNumber),
        (l10n.encryptionFingerprintOld, previousSafetyNumber),
        (l10n.encryptionFingerprintYours, ourNumber),
      ],
    };
  }

  /// Whether the first choice is what we would do. It never leads away from
  /// encryption, nor past the comparison of a new key.
  bool get _isAdvised => switch (state) {
    EncryptionStateNone() ||
    EncryptionStateOfferReceived() ||
    EncryptionStateEstablished(peerClosed: true) => true,
    EncryptionStateStopped(:final reason) => canStartAfter(reason),
    EncryptionStateNegotiating() || EncryptionStateKeyChanged() => false,
    EncryptionStateEstablished(:final verified) => !verified,
  };

  Widget _buildChoice(
    String label,
    VoidCallback? onPressed, {
    required bool isAdvised,
  }) => isAdvised
      ? FilledButton(onPressed: onPressed, child: Text(label))
      : TextButton(onPressed: onPressed, child: Text(label));
}

class _Fingerprint extends StatelessWidget {
  const new(this.label, this.number);

  final String label;
  final String number;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Two people read it to each other line by line.
    final groups = number.split(' ');
    final half = groups.length ~/ 2;
    return Material(
      color: ObbyColors.of(context).pane,
      borderRadius: BorderRadius.circular(ObbyRadius.control),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(label, style: text.labelSmall),
                  Text(
                    '${groups.take(half).join(' ')}\n'
                    '${groups.skip(half).join(' ')}',
                    textDirection: .ltr,
                    style: text.bodyLarge!.mono,
                  ),
                ],
              ),
            ),
            CopyButton(number),
          ],
        ),
      ),
    );
  }
}
