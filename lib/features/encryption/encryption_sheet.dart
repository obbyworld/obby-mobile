import 'dart:async';

import 'package:flutter/foundation.dart';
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
void showEncryptionSheet(BuildContext context, Session session, String nick) =>
    unawaited(
      showObbySheet<void>(
        context,
        name: encryptionRoute,
        child: _LiveDetails(session, nick),
      ),
    );

class _LiveDetails extends StatefulWidget {
  const new(this.session, this.nick);

  final Session session;
  final String nick;

  @override
  State<_LiveDetails> createState() => _LiveDetailsState();
}

class _LiveDetailsState extends State<_LiveDetails> {
  late final ValueListenable<TargetSummary?> _target = widget.session.targetOf(
    widget.nick,
  );
  String? _number;

  @override
  void initState() {
    super.initState();
    _number = _target.value?.safetyNumber;
    _target.addListener(_onTarget);
  }

  @override
  void dispose() {
    _target.removeListener(_onTarget);
    super.dispose();
  }

  /// What the reader compares here is no longer the key that they would decide
  /// about, so they start over.
  void _onTarget() {
    final before = _number;
    _number = _target.value?.safetyNumber;
    if (before != null && _number != before) closeEncryption(context);
  }

  @override
  Widget build(BuildContext context) {
    final _LiveDetails(:session, :nick) = widget;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _target,
        session.keys,
        session.state,
        session.encryptionRequests,
      ]),
      builder: (context, _) => FutureBuilder(
        future: session.safetyNumber(),
        builder: (context, ours) => EncryptionDetails(
          _target.value?.encryption ?? const EncryptionStateNone(),
          keys: session.keys.value,
          nick: _target.value?.name ?? nick,
          theirNumber: _target.value?.safetyNumber,
          ourNumber: ours.data,
          isRefused:
              session.encryptionRequests.value[session.fold(nick)]?.isRefused ??
              false,
          send: session.state.value.phase == .registered ? session.send : null,
        ),
      ),
    );
  }
}

class EncryptionDetails extends StatelessWidget {
  const new(
    this.state, {
    required this.keys,
    required this.nick,
    required this.theirNumber,
    required this.ourNumber,
    required this.send,
    this.isRefused = false,
    super.key,
  });

  final EncryptionState state;
  final KeysStatus keys;
  final String nick;

  /// The safety number of the key [state] is about.
  final String? theirNumber;

  /// Null before our first encrypted chat.
  final String? ourNumber;

  /// Whether the disk refused what the reader asked for last.
  final bool isRefused;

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
          if (state is EncryptionStateOfferReceived)
            Text(l10n.encryptionNotYet),
          for (final (label, number) in numbers)
            if (number != null) _Fingerprint(label, number),
          if (numbers.isNotEmpty && theirNumber != null && ourNumber != null)
            Text(l10n.encryptionProof, style: text.bodySmall),
          Text(l10n.encryptionVisible, style: text.bodySmall),
          if (isRefused)
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.encryptionKeysRefused,
                style: text.bodyMedium!.copyWith(
                  color: ObbyColors.of(context).danger,
                ),
              ),
            ),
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
  }) {
    // The key ends a press when the button changes under the finger.
    final key = ValueKey(label);
    return isAdvised
        ? FilledButton(key: key, onPressed: onPressed, child: Text(label))
        : TextButton(key: key, onPressed: onPressed, child: Text(label));
  }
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
