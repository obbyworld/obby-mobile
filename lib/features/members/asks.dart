import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/refusal_text.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Asks the server for something, and keeps why it said no.
mixin Asks<T extends StatefulWidget> on SheetForm<T> {
  String? failure;

  /// Whether it worked and the reader still waits for it.
  Future<bool> attempt(Future<Answer> Function() ask) async {
    setState(() {
      isWaiting = true;
      failure = null;
    });
    final answer = await ask();
    if (!mounted) return false;
    setState(() {
      isWaiting = false;
      failure = answer.worked
          ? null
          : failureText(answer.event, L10n.of(context));
    });
    return answer.worked;
  }
}

/// Why something did not work. [event] is what came back, if anything: when the
/// server gave no reason, it is what we went by.
String failureText(ObbyEvent? event, L10n l10n) => switch (event) {
  ObbyEventRawLine(message: RawMessage(:final params)) => l10n.accountRefused(
    shownName(params.last),
  ),
  ObbyEventServerReply(:final text) => l10n.accountRefused(shownName(text)),
  ObbyEventCommandRefused(:final reason) => refusalText(reason, l10n),
  ObbyEventLineRefused() => l10n.accountInvalid,
  ObbyEventSendFailed(:final reason) ||
  ObbyEventChannelListFailed(:final reason) => _sendFailureText(reason, l10n),
  ObbyEventMasksListed() => l10n.moderationUnchanged,
  ObbyEventModelChanged() => l10n.channelSettingsUnchanged,
  null ||
  ObbyEventEventsLost() ||
  ObbyEventSendConfirmed() ||
  ObbyEventRegistered() ||
  ObbyEventLoggedIn() ||
  ObbyEventLoggedOut() ||
  ObbyEventLoginStep() ||
  ObbyEventSaslFailed() ||
  ObbyEventTwoFactor() ||
  ObbyEventAccount() ||
  ObbyEventAuthToken() ||
  ObbyEventNickInUse() ||
  ObbyEventLinkDead() ||
  ObbyEventReconnectAfter() ||
  ObbyEventStsPolicy() ||
  ObbyEventCapabilitiesAcknowledged() ||
  ObbyEventIsupportToken() ||
  ObbyEventNamedModesOffered() ||
  ObbyEventAllowedCommandsChanged() ||
  ObbyEventServicesChanged() ||
  ObbyEventPersistenceChanged() ||
  ObbyEventBouncerNetworkChanged() ||
  ObbyEventBouncerNetworkRemoved() ||
  ObbyEventBotsChanged() ||
  ObbyEventPresenceChanged() ||
  ObbyEventTypingChanged() ||
  ObbyEventPushRegistered() ||
  ObbyEventPushUnregistered() ||
  ObbyEventVoice() ||
  ObbyEventCallOfferNeeded() ||
  ObbyEventCallEnded() ||
  ObbyEventKeysChanged() ||
  ObbyEventKeysRejected() ||
  ObbyEventEncryptionChanged() ||
  ObbyEventMessageWithheld() ||
  ObbyEventTagMessage() ||
  ObbyEventHistoryPage() ||
  ObbyEventHistoryFailed() ||
  ObbyEventHistoryGap() ||
  ObbyEventChannelsListed() ||
  ObbyEventMessageOfTheDay() ||
  ObbyEventInviteLinks() ||
  ObbyEventInvited() => l10n.accountNoAnswer,
};

String _sendFailureText(SendFailure reason, L10n l10n) => switch (reason) {
  SendFailureRefused(:final text) => l10n.accountRefused(shownName(text)),
  SendFailureMissingCapability() => l10n.accountNotOffered,
  SendFailureDisconnected() => l10n.channelsNotConnected,
  SendFailureUnanswered() => l10n.accountNoAnswer,
  SendFailureTooLong() => l10n.profileTooLong,
  SendFailureInsecureLink() => l10n.accountNotEncrypted,
  SendFailureInvalid() || SendFailureWithheld() => l10n.accountInvalid,
};
