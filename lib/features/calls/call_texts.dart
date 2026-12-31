import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Why a call is over, or null when the reader ended it.
String? whyOver(L10n l10n, CallEnd reason) => switch (reason) {
  CallEndLeft() => null,
  CallEndParted() || CallEndNotInChannel() => l10n.callsParted,
  CallEndKicked() => l10n.callsKicked,
  CallEndQuit() || CallEndDisconnected() || CallEndRemoved() => l10n.callsLost,
  CallEndChannelRenamed(:final to) => l10n.callsRenamed(shownName(to)),
  CallEndNickChanged() => l10n.callsNickChanged,
  CallEndRefused(error: 'room_full') => l10n.callsFull,
  CallEndRefused() => l10n.callsRefused,
  CallEndUnanswered() => l10n.callsUnanswered,
  CallEndUnsupported() => l10n.callsUnsupported,
  CallEndTakenOver() => l10n.callsTakenOver,
};

Map<String, String> _metadataOf(Call call) =>
    call.session.targetOf(call.channel).value?.channelMetadata ?? const {};

/// The channel, as the lists of chats call it.
String titleOf(Call call) => channelTitle(call.channel, _metadataOf(call));

/// How far a call is, on one line, after the real name of a channel that calls
/// itself something else.
String statusOf(L10n l10n, Call call) => [
  if (displayNameIn(_metadataOf(call)) != null) shownName(call.channel),
  _phaseOf(l10n, call),
].join(' · ');

String _phaseOf(L10n l10n, Call call) => switch (call.phase.value) {
  CallJoining() => l10n.channelsConnecting,
  CallNeedsConsent() => l10n.callsJoin,
  CallRunning() => l10n.channelsInCall(
    call.session.state.value.call?.participants.length ?? 1,
  ),
  CallReturning() => l10n.callsReconnecting,
  CallOver(:final reason) => whyOver(l10n, reason) ?? '',
};
