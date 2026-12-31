import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = OptionalMethodChannel('world.obby.mobile/notifications');

typedef NotifiedMessage = ({String sender, String text, int timeMs});

/// Which chat a notification is about. There is one for each.
@immutable
final class NotifiedChat {
  const new(this.server, this.chat);

  /// Null for what we did not write, since any app can open ours.
  static NotifiedChat? fromTag(String tag) {
    try {
      return switch (jsonDecode(tag)) {
        [final String server, final String chat] => NotifiedChat(server, chat),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  final String server;

  /// Its folded name.
  final String chat;

  String get _tag => jsonEncode([server, chat]);
}

/// Shows [messages], the oldest first, and a [note] of ours after them. The
/// phone makes a sound with [isNews]. Without it, a notification that the
/// reader wiped away does not come back.
///
/// [hidden] is all that a locked phone says, besides the [network].
Future<void> showNotification(
  NotifiedChat chat, {
  required List<NotifiedMessage> messages,
  required String? note,
  required String me,
  required String? channel,
  required String network,
  required String hidden,
  required String kind,
  required String answer,
  required String markRead,
  required bool isEncrypted,
  required bool isNews,
}) => _channel.invokeMethod('show', {
  'tag': chat._tag,
  'note': note,
  'me': me,
  'channel': channel,
  'network': network,
  'hidden': hidden,
  'kind': kind,
  'answer': answer,
  'markRead': markRead,
  'isEncrypted': isEncrypted,
  'isNews': isNews,
  'messages': [
    for (final (:sender, :text, :timeMs) in messages)
      {'sender': sender, 'text': text, 'timeMs': timeMs},
  ],
});

Future<void> removeNotification(NotifiedChat chat) =>
    _channel.invokeMethod('remove', chat._tag);

/// Those on the screen, which can be from an earlier run of the app.
Future<List<NotifiedChat>> shownNotifications() async => [
  for (final tag
      in await _channel.invokeListMethod<String>('shown') ?? const <String>[])
    ?NotifiedChat.fromTag(tag),
];

/// The chats whose notification the reader presses, which can start the app.
Stream<NotifiedChat> get pressedChats =>
    const EventChannel('world.obby.mobile/pressed_chats')
        .receiveBroadcastStream()
        .cast<String>()
        .map(NotifiedChat.fromTag)
        .where((chat) => chat != null)
        .cast();

/// Asks the reader when the system wants that, and tells whether it shows our
/// notifications.
Future<bool> allowNotifications() async =>
    await _channel.invokeMethod<bool>('allow') ?? false;

/// Opens the page of the system for our notifications, which are of this
/// [kind].
Future<void> openNotificationSettings({required String kind}) =>
    _channel.invokeMethod('openSettings', kind);
