import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/saying.dart';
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
    final target = scope.targetOf(scope.target);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: showsPictures(context) ? 68 : 16,
            end: 16,
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([target, scope.keys]),
            builder: (context, _) =>
                _buildFailure(context, failure, target.value),
          ),
        ),
      ],
    );
  }

  Widget _buildFailure(
    BuildContext context,
    SendFailure failure,
    TargetSummary? target,
  ) {
    final l10n = L10n.of(context);
    final isPlain = send.isPrivate && _sendsPlain(target);
    final needsLock = isPlain && message.encryption is MessageEncryptionFile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          needsLock ? l10n.fileNotEncrypted : _reasonOf(failure, l10n),
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: ObbyColors.of(context).danger),
        ),
        Wrap(
          children: [
            if (!needsLock)
              _buildButton(
                isPlain ? l10n.serverSendPlain : l10n.chatTryAgain,
                () => scope.sendAgain(send, mayBePlain: isPlain),
              ),
            if (message.text.isNotEmpty)
              _buildButton(
                l10n.messageCopy,
                () => copyMessage(context, message),
              ),
            _buildButton(l10n.chatDelete, () => scope.forgetSend(send)),
          ],
        ),
      ],
    );
  }

  bool _sendsPlain(TargetSummary? target) =>
      !scope.keys.value.isBlocking &&
      !(target?.encryption.isMeantEncrypted ?? false);

  // The key ends a press when the button changes under the finger.
  Widget _buildButton(String label, VoidCallback onPressed) => TextButton(
    key: ValueKey(label),
    style: TextButton.styleFrom(
      padding: const EdgeInsetsDirectional.only(end: 16),
      minimumSize: const Size.square(48),
      alignment: AlignmentDirectional.centerStart,
    ),
    onPressed: onPressed,
    child: Text(label),
  );

  String _reasonOf(SendFailure failure, L10n l10n) => switch (failure) {
    SendFailureRefused(:final text) => l10n.chatNotSentBecause(
      '\u2068${shownName(text)}\u2069',
    ),
    SendFailureDisconnected() => l10n.chatNotSentOffline,
    SendFailureUnanswered() => l10n.chatNotConfirmed,
    SendFailureWithheld(:final reason) => withheldReason(reason, l10n),
    SendFailureTooLong() => l10n.profileTooLong,
    SendFailureInsecureLink() => l10n.composerInsecureLink,
    SendFailureMissingCapability() || SendFailureInvalid() => l10n.chatNotSent,
  };
}
