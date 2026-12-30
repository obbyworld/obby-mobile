import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/gap_row.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

final _start = DateTime(2026, 3, 14, 9, 30);

ChatMessage demoMessage(
  String sender,
  String text, {
  Duration after = Duration.zero,
  MessageKind kind = const MessageKindPrivmsg(),
  String? msgid,
  String? account,
  String? context,
  String? recipient,
  bool mentionsMe = false,
  bool historical = false,
  bool own = false,
  Map<String, String> tags = const {},
  String? replyTo,
  Map<String, List<String>> reactions = const {},
  LinkPreview? linkPreview,
  MessageEncryption? encryption,
  Redaction? redacted,
}) => ChatMessage(
  key: MessageKey(timeMs: _start.add(after).millisecondsSinceEpoch, seq: 0),
  msgid: msgid,
  sender: sender,
  kind: kind,
  text: text,
  account: account,
  context: context,
  recipient: recipient,
  mentionsMe: mentionsMe,
  tags: tags,
  historical: historical,
  own: own,
  replyTo: replyTo,
  reactions: reactions,
  linkPreview: linkPreview,
  encryption: encryption,
  redacted: redacted,
);

List<SavedMessage> demoSaved(List<ChatMessage> messages) => [
  for (final (index, message) in messages.indexed)
    SavedMessage(id: index, message: message),
];

/// The rows of messages without a gap.
List<ChatLine> linesOf(
  List<SavedMessage> saved, {
  required CaseFolded Function(String nick) fold,
  required bool Function(MessageKind kind) shows,
}) => itemsOf(
  [
    HistoryWindow(
      messages: saved,
      older: const NothingSaved(),
      newer: const NothingSaved(),
    ),
  ],
  fold: fold,
  shows: shows,
).cast();

Person demoPerson(
  String nick, {
  String? account,
  bool bot = false,
  bool operator = false,
  Map<String, String> metadata = const {},
}) => Person(
  nick: nick,
  account: account,
  bot: bot,
  operator: operator,
  metadata: metadata,
);

const demoAbilities = Abilities(
  reply: true,
  react: true,
  unreact: true,
  delete: true,
);

ChatScope demoScope({
  Map<String, Person> people = const {},
  ValueChanged<String>? onReplyTo,
  ValueChanged<String>? onPerson,
  ValueChanged<ServerLink>? onIrcLink,
  bool marksMentions = true,
  bool swipesToReply = false,
  Abilities can = demoAbilities,
  ValueChanged<Command>? send,
  ValueChanged<PendingSend>? sendAgain,
  ValueChanged<PendingSend>? forgetSend,
  ValueChanged<ChatMessage>? onReply,
  ValueNotifier<List<String>>? recentEmoji,
}) => ChatScope(
  target: '#general',
  me: 'Matt',
  can: can,
  send: send ?? (_) {},
  sendAgain: sendAgain ?? (_) {},
  forgetSend: forgetSend ?? (_) {},
  onReply: onReply ?? (_) {},
  recentEmoji: recentEmoji ?? ValueNotifier(const []),
  emojiTone: ValueNotifier(0),
  fold: (name) => name.toLowerCase(),
  personOf: (nick) => ValueNotifier(people[nick.toLowerCase()]),
  parser: MessageParser(
    linkLabel: ChatLink.labelOf,
    fold: (text) => text.toLowerCase(),
    names: const ['matt'],
  ),
  avatars: (context, metadata, fallback) => fallback,
  onReplyTo: onReplyTo ?? (_) {},
  onPerson: onPerson ?? (_) {},
  onIrcLink: onIrcLink ?? (_) {},
  channelAction: (channel) => () {},
  marksMentions: marksMentions,
  swipesToReply: swipesToReply,
);

final Map<String, Person> demoPeople = {
  'grace': demoPerson(
    'grace',
    account: 'grace',
    metadata: {'display-name': 'Grace Hopper'},
  ),
  'linus': demoPerson('linus', operator: true),
  'deploybot': demoPerson('deploybot', bot: true),
};

final List<ChatMessage> demoMessages = [
  demoMessage(
    'ada',
    '',
    kind: const MessageKindJoin(netjoin: false),
    historical: true,
  ),
  demoMessage(
    'grace',
    'The bridge dropped again last night, **right after** the cert renewal.',
    after: const Duration(minutes: 1),
    account: 'grace',
    msgid: 'a',
  ),
  demoMessage(
    'grace',
    'Logs are in #ops, or here: https://logs.example.org/bridge/2026-03-14',
    after: const Duration(minutes: 2),
    account: 'grace',
    msgid: 'b',
    linkPreview: const LinkPreview(
      title: 'Bridge reconnects, 14 March',
      snippet: 'Three timeouts between 02:10 and 02:14, then a clean session.',
    ),
  ),
  demoMessage(
    'linus',
    'matt: can you look at the retry timer? I think it starts at zero.',
    after: const Duration(minutes: 3),
    msgid: 'c',
    replyTo: 'a',
    mentionsMe: true,
    reactions: const {
      '👀': ['Matt'],
      '👍': ['ada', 'grace'],
    },
  ),
  demoMessage('Matt', 'On it.', after: const Duration(minutes: 4), own: true),
  demoMessage(
    'ada',
    'opens the coffee tin',
    after: const Duration(minutes: 5),
    kind: const MessageKindCtcp(command: 'ACTION'),
  ),
  demoMessage(
    'ada',
    'fix the retry timer',
    after: const Duration(minutes: 6),
    kind: const MessageKindTopic(),
  ),
  demoMessage(
    'deploybot',
    'Build 412 passed.',
    after: const Duration(minutes: 7),
    kind: const MessageKindNotice(),
  ),
  demoMessage(
    'ada',
    'the staging password is the old one',
    after: const Duration(minutes: 8),
    context: '#general',
    recipient: 'Matt',
  ),
  demoMessage(
    'grace',
    'oops',
    after: const Duration(minutes: 9),
    account: 'grace',
    redacted: const Redaction(by: 'linus', reason: 'wrong channel'),
  ),
];

/// One person who writes a line now and then, so every line has a header.
final List<ChatMessage> demoLongRun = [
  for (final (index, text) in const [
    'The first node is back.',
    'Second one too, it took a while to sync.',
    'The third refuses the new cert. I will copy it by hand and try again.',
    'That was it.',
    'All green.',
    'Going for lunch.',
    'Back.',
  ].indexed)
    demoMessage(
      'grace',
      text,
      after: Duration(minutes: index * 11),
      account: 'grace',
    ),
];

final List<ChatMessage> demoLong = [
  demoMessage(
    'grace',
    'What happened tonight, for those who slept:\n'
        '- 02:10 the bridge lost its connection to the relay\n'
        '- 02:11 it tried again, but the timer started at zero, so it tried '
        'forty times in one second\n'
        '- 02:12 the relay banned it for ten minutes\n'
        '- 02:22 the ban ended and the same thing happened again\n\n'
        'The fix is in the config:\n'
        '```toml\n[retry]\nfirst = "5s"\nmost = "5m"\n```\n'
        'Please check your own nodes in #ops, the default is wrong in every '
        'version before 2.4.',
    msgid: 'a',
    account: 'grace',
  ),
  demoMessage(
    'linus',
    'matt: ${'can you look at the other nodes as well? ' * 12}',
    after: const Duration(minutes: 1),
    mentionsMe: true,
    msgid: 'b',
  ),
  demoMessage('Matt', 'On it.', after: const Duration(minutes: 2), own: true),
];

/// Messages behind a gap, and ours on their way to the server.
List<ChatItem> get demoWaiting {
  final saved = demoSaved([
    demoMessage('grace', 'The release goes out at noon.'),
    demoMessage(
      'grace',
      'Done. Who tells the others?',
      after: const Duration(hours: 3),
    ),
  ]);
  const nothing = NothingSaved();
  return itemsOf(
    [
      for (final one in saved)
        HistoryWindow(messages: [one], older: nothing, newer: nothing),
    ],
    fold: (nick) => nick.toLowerCase(),
    shows: (_) => true,
    sends: [
      _demoSend(10, 'I can', failure: const SendFailureDisconnected()),
      _demoSend(
        11,
        'I will write to everybody in the channel',
        failure: const SendFailureRefused(
          code: '404',
          text: 'Cannot send to channel (+m)',
        ),
      ),
      _demoSend(12, 'Still there?'),
    ],
    messageOf: (send) => demoMessage(
      'Matt',
      (send.command as CommandSend).text,
      after: const Duration(hours: 3, minutes: 1),
      own: true,
    ),
  );
}

PendingSend _demoSend(int id, String text, {SendFailure? failure}) =>
    PendingSend(
      id: id,
      chat: 1,
      timeMs: 0,
      command: CommandSend(id: id, target: '#general', text: text),
      failure: failure == null ? null : jsonEncode(failure.toJson()),
    );

class ChatDemo extends StatelessWidget {
  new({List<ChatMessage>? messages, List<ChatItem>? items, super.key})
    : items =
          items ??
          linesOf(
            demoSaved(messages ?? demoMessages),
            fold: (nick) => nick.toLowerCase(),
            shows: (_) => true,
          );

  final List<ChatItem> items;
  final ChatScope _scope = demoScope(people: demoPeople);

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      for (final item in items)
        switch (item) {
          ChatLine() => ChatRow(item, scope: _scope, key: ValueKey(item.id)),
          ChatGap() => GapRow(item, isOnline: true, fill: () async => false),
        },
    ],
  );
}
