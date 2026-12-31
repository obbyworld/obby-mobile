import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/composer/refusal.dart';
import 'package:obby_mobile/features/chat/message_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

SendFailure? failureOf(PendingSend send) => switch (send.failure) {
  null => null,
  final failure => SendFailure.fromJson(
    jsonDecode(failure) as Map<String, dynamic>,
  ),
};

/// Our message until the server confirms it. One that waits looks almost like
/// any other, and one that failed says why.
class WaitingRow extends StatelessWidget {
  const new(
    this.send,
    this.message, {
    required this.scope,
    required this.child,
    super.key,
  });

  final PendingSend send;
  final ChatMessage message;
  final ChatScope scope;
  final Widget child;

  static const _fade = Duration(milliseconds: 800);

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final failure = failureOf(send);
    if (failure == null) {
      return Semantics(
        label: l10n.chatSending,
        child: TweenAnimationBuilder(
          tween: Tween<double>(begin: 1, end: 0.6),
          duration: _fade,
          // Most messages are confirmed before we begin to fade them.
          curve: const Interval(0.6, 1),
          builder: (_, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: child,
        ),
      );
    }
    final colors = ObbyColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: showsPictures(context) ? 68 : 16,
            end: 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _reasonOf(failure, l10n),
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.danger),
              ),
              Wrap(
                children: [
                  for (final (label, onPressed) in [
                    (
                      _buildSendAgain(failure, l10n),
                      () => scope.sendAgain(send),
                    ),
                    (
                      Text(l10n.messageCopy),
                      () => copyMessage(context, message),
                    ),
                    (Text(l10n.chatDelete), () => scope.forgetSend(send)),
                  ])
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsetsDirectional.only(end: 16),
                        minimumSize: const Size.square(48),
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      onPressed: onPressed,
                      child: label,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSendAgain(SendFailure failure, L10n l10n) {
    final CommandSend(:target) = send.command as CommandSend;
    return ValueListenableBuilder(
      valueListenable: scope.targetOf(target),
      builder: (context, summary, _) => Text(
        _wouldLosePrivacy(failure, summary)
            ? l10n.serverSendPlain
            : l10n.chatTryAgain,
      ),
    );
  }

  /// Whether the message was meant to be encrypted, or may have been, and would
  /// now leave as plain text.
  bool _wouldLosePrivacy(SendFailure failure, TargetSummary? summary) =>
      switch (summary?.encryption ?? const EncryptionStateNone()) {
        EncryptionStateNone() || EncryptionStateOfferReceived() =>
          failure is SendFailureWithheld || summary?.safetyNumber != null,
        EncryptionStateNegotiating() ||
        EncryptionStateEstablished() ||
        EncryptionStateKeyChanged() ||
        EncryptionStateStopped() => false,
      };

  String _reasonOf(SendFailure failure, L10n l10n) => switch (failure) {
    SendFailureRefused(:final text) => l10n.chatNotSentBecause(
      '\u2068${shownName(text)}\u2069',
    ),
    SendFailureDisconnected() => l10n.chatNotSentOffline,
    SendFailureUnanswered() => l10n.chatNotConfirmed,
    SendFailureWithheld(:final reason) => withheldReason(reason, l10n),
    SendFailureTooLong() => l10n.profileTooLong,
    SendFailureMissingCapability() || SendFailureInvalid() => l10n.chatNotSent,
  };
}
