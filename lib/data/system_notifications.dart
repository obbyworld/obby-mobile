import 'dart:convert';

import 'package:flutter/services.dart';

const _channel = OptionalMethodChannel('world.obby.mobile/notifications');
const _presses = OptionalMethodChannel('world.obby.mobile/press');

/// The sender is null for the reader.
typedef NotifiedMessage = ({String? sender, String text, int timeMs});

/// Which chat a notification is about, by its folded name. There is one for
/// each.
typedef NotifiedChat = ({String server, String chat});

/// Null for what we did not write, since any app can open ours.
NotifiedChat? _chatOf(String tag) => switch (_decoded(tag)) {
  [final String server, final String chat] => (server: server, chat: chat),
  _ => null,
};

String _tagOf(NotifiedChat about) => jsonEncode([about.server, about.chat]);

Object? _decoded(String json) {
  try {
    return jsonDecode(json);
  } on FormatException {
    return null;
  }
}

/// What a notification said when the reader pressed one of its buttons. The
/// chat can be another one by the time we act.
typedef Press = ({
  String id,
  NotifiedChat about,
  DateTime time,

  /// The time of the last message it showed.
  int shownMs,
  bool wasEncrypted,

  /// Of whoever sent that message, when we knew it.
  String? account,

  /// Null marks the chat as read.
  String? answer,
});

/// What a notification is about, for the next run.
({NotifiedChat chat, int shownMs, bool wasEncrypted, String? account})?
_aboutOf(String about) => switch (_decoded(about)) {
  [
    final String server,
    final String chat,
    final int shownMs,
    final bool wasEncrypted,
    final String? account,
  ] =>
    (
      chat: (server: server, chat: chat),
      shownMs: shownMs,
      wasEncrypted: wasEncrypted,
      account: account,
    ),
  _ => null,
};

Press? _pressOf(Object? call) => switch (call) {
  {
    'id': final String id,
    'about': final String about,
    'pressedMs': final int pressedMs,
    'answer': final String? answer,
  } =>
    switch (_aboutOf(about)) {
      (:final chat, :final shownMs, :final wasEncrypted, :final account)? => (
        id: id,
        about: chat,
        time: DateTime.fromMillisecondsSinceEpoch(pressedMs),
        shownMs: shownMs,
        wasEncrypted: wasEncrypted,
        account: account,
        answer: answer,
      ),
      null => null,
    },
  _ => null,
};

/// Hands every press to [act], also those from before now. It tells whether
/// that is done, or else the system asks again later.
void onPress(Future<bool> Function(Press press) act) =>
    _presses.setMethodCallHandler(
      (call) async => switch (_pressOf(call.arguments)) {
        final press? => await act(press),
        null => true,
      },
    );

/// Shows [messages], the oldest first, and a [note] of ours after them. Only
/// with [isNews] it comes back after the reader wiped it away.
///
/// [hidden] is all that a locked phone says, besides the [network].
Future<void> showNotification(
  NotifiedChat about, {
  required List<NotifiedMessage> messages,
  required String? note,
  required String me,
  required String? channel,
  required String network,
  required String hidden,
  required String kind,
  required String answer,
  required bool canAnswer,
  required String markRead,
  required int shownMs,
  required bool isEncrypted,
  required String? account,
  required bool isNews,
  required bool makesSound,
}) => _channel.invokeMethod('show', {
  'tag': _tagOf(about),
  'about': jsonEncode([
    about.server,
    about.chat,
    shownMs,
    isEncrypted,
    account,
  ]),
  'note': note,
  'me': me,
  'channel': channel,
  'network': network,
  'hidden': hidden,
  'kind': kind,
  'answer': answer,
  'canAnswer': canAnswer,
  'markRead': markRead,
  'isEncrypted': isEncrypted,
  'isNews': isNews,
  'makesSound': makesSound,
  'messages': [
    for (final (:sender, :text, :timeMs) in messages)
      {'sender': sender, 'text': text, 'timeMs': timeMs},
  ],
});

Future<void> removeNotification(NotifiedChat about) =>
    _channel.invokeMethod('remove', _tagOf(about));

/// Those on the screen, which can be from an earlier run of the app, with the
/// time of the last message in each.
Future<Map<NotifiedChat, ({int shownMs, bool wasEncrypted})>>
shownNotifications() async => {
  for (final about
      in await _channel.invokeListMethod<String>('shown') ?? const <String>[])
    if (_aboutOf(about)
        case (:final chat, :final shownMs, :final wasEncrypted, account: _)?)
      chat: (shownMs: shownMs, wasEncrypted: wasEncrypted),
};

/// The chats whose notification the reader presses, which can start the app.
Stream<NotifiedChat> get pressedChats =>
    const EventChannel('world.obby.mobile/pressed_chats')
        .receiveBroadcastStream()
        .cast<String>()
        .map(_chatOf)
        .where((chat) => chat != null)
        .cast();

/// Asks the reader when the system wants that, and tells whether it shows our
/// notifications.
Future<bool> allowNotifications() async =>
    await _channel.invokeMethod<bool>('allow') ?? false;

/// The same without a question.
Future<bool> areNotificationsAllowed() async =>
    await _channel.invokeMethod<bool>('isAllowed') ?? false;

/// What the reader calls another app, or null for this one.
Future<String?> nameOfApp(String package) =>
    _channel.invokeMethod('nameOfApp', package);

/// Opens the page of the system for our notifications, which are of this
/// [kind].
Future<void> openNotificationSettings({required String kind}) =>
    _channel.invokeMethod('openSettings', kind);
