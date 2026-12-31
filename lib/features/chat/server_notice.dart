import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';

enum NoticeKind {
  said,

  /// The server refused something.
  problem,

  /// What came back for a command that the reader typed.
  answer,

  /// The message of the day, which every connection brings again.
  welcome;

  /// Its lines are set for a terminal.
  bool get isPreformatted => this == answer || this == welcome;
}

/// Something the server said to us alone.
@immutable
final class ServerNotice {
  const new({
    required this.id,
    required this.time,
    required this.text,
    this.kind = .said,
  });

  static const mostCharacters = 20000;

  /// Counts up.
  final int id;
  final DateTime time;
  final String text;
  final NoticeKind kind;

  ServerNotice withLine(String line) => ServerNotice(
    id: id,
    time: time,
    text: text.length < mostCharacters ? '$text\n$line' : text,
    kind: kind,
  );
}

typedef NoticeText = ({NoticeKind kind, String text});

final _number = RegExp(r'^[2-7]\d\d$');

/// Ends of lists, and what a server tells without being asked: our modes, the
/// address and the age of a channel, our host, and what we follow of others.
const _silent = {'221', '328', '329', '369', '374', '396', '770'};

/// What of [event] is for the notices, or null. Until the server is done with
/// its [isGreeting], it counts its users and refuses commands of ours that it
/// does not know, and nobody asked for that.
NoticeText? noticeOf(ObbyEvent event, {required bool isGreeting}) {
  switch (event) {
    case ObbyEventServerReply(:final severity, :final text):
      return (kind: severity == .fail ? .problem : .said, text: text);
    case ObbyEventChannelListFailed(reason: SendFailureRefused(:final text)):
      return (kind: .answer, text: text);
    case ObbyEventMessageOfTheDay(:final text?):
      return (kind: isGreeting ? .welcome : .answer, text: text);
    case ObbyEventRawLine(message: RawMessage(:final command, :final params))
        when params.isNotEmpty:
      final text = params.last;
      return switch (command.toUpperCase()) {
        'NOTICE' || 'PRIVMSG' || 'WALLOPS' => (kind: .said, text: text),
        'ERROR' => (kind: .problem, text: text),
        // The first word is our nick, and the second the name of the topic.
        '704' || '705' || '706' when !isGreeting => (kind: .answer, text: text),
        final number
            when !isGreeting &&
                _number.hasMatch(number) &&
                !_silent.contains(number) =>
          number.startsWith(RegExp('[45]'))
              ? (
                  kind: .problem,
                  text: [
                    if (params.length > 2)
                      params.sublist(1, params.length - 1).join(' '),
                    text,
                  ].join(': '),
                )
              : (kind: .answer, text: params.skip(1).join(' ')),
        _ => null,
      };
    case ObbyEventCapabilitiesAcknowledged() ||
        ObbyEventRegistered() ||
        ObbyEventIsupportToken() ||
        ObbyEventLoggedIn() ||
        ObbyEventLoggedOut() ||
        ObbyEventLoginStep() ||
        ObbyEventSaslFailed() ||
        ObbyEventAccount() ||
        ObbyEventTwoFactor() ||
        ObbyEventPersistenceChanged() ||
        ObbyEventBouncerNetworkChanged() ||
        ObbyEventBouncerNetworkRemoved() ||
        ObbyEventStsPolicy() ||
        ObbyEventNickInUse() ||
        ObbyEventModelChanged() ||
        ObbyEventCaughtUp() ||
        ObbyEventLinkDead() ||
        ObbyEventReconnectAfter() ||
        ObbyEventAllowedCommandsChanged() ||
        ObbyEventBotsChanged() ||
        ObbyEventAuthToken() ||
        ObbyEventServicesChanged() ||
        ObbyEventPushRegistered() ||
        ObbyEventPushUnregistered() ||
        ObbyEventVoice() ||
        ObbyEventCallOfferNeeded() ||
        ObbyEventCallEnded() ||
        ObbyEventEncryptionChanged() ||
        ObbyEventKeysChanged() ||
        ObbyEventKeysRejected() ||
        ObbyEventMessageWithheld() ||
        ObbyEventTypingChanged() ||
        ObbyEventPresenceChanged() ||
        ObbyEventSendConfirmed() ||
        ObbyEventSendFailed() ||
        ObbyEventHistoryPage() ||
        ObbyEventHistoryFailed() ||
        ObbyEventHistoryGap() ||
        ObbyEventMasksListed() ||
        ObbyEventChannelsListed() ||
        ObbyEventChannelListFailed() ||
        ObbyEventMessageOfTheDay() ||
        ObbyEventInviteLinks() ||
        ObbyEventNamedModesOffered() ||
        ObbyEventInvited() ||
        ObbyEventCommandRefused() ||
        ObbyEventLineRefused() ||
        ObbyEventRawLine() ||
        ObbyEventTagMessage() ||
        ObbyEventEventsLost():
      return null;
  }
}
