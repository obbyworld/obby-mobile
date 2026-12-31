import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/event_text.dart';
import 'package:obby_mobile/l10n/app_localizations_en.dart';

import '../../../tool/demo/messages.dart';

String? _text(List<ChatMessage> messages) {
  final lines = linesOf(
    demoSaved(messages),
    fold: (nick) => nick,
    hides: (_) => false,
  );
  return eventTextOf(
    lines.single,
    L10nEn(),
    demoScope().parser,
  )?.replaceAll(RegExp('[\u2068\u2069]'), '');
}

String? _one(MessageKind kind, [String text = '']) =>
    _text([demoMessage('ada', text, kind: kind, historical: true)]);

void main() {
  test('each event is a sentence', () {
    expect(_one(const MessageKindJoin(netjoin: false)), 'ada joined');
    expect(_one(const MessageKindPart()), 'ada left');
    expect(_one(const MessageKindPart(), 'lunch'), 'ada left (lunch)');
    expect(
      _one(const MessageKindQuit(netsplit: false), 'bye'),
      'ada quit (bye)',
    );
    expect(
      _one(const MessageKindKick(target: 'bob'), 'spam'),
      'ada kicked bob (spam)',
    );
    expect(
      _one(const MessageKindNick(newNick: 'adele')),
      'ada is now known as adele',
    );
    expect(
      _one(const MessageKindTopic(), 'tea'),
      'ada changed the topic to: tea',
    );
    expect(_one(const MessageKindTopic()), 'ada removed the topic');
    expect(_one(const MessageKindMode(), '+o bob'), 'ada sets mode: +o bob');
    expect(
      _one(const MessageKindMode(), '+b bob!*@*'),
      'ada sets mode: +b bob!*@*',
    );
    expect(
      _one(const MessageKindCtcp(command: 'VERSION')),
      'ada sent a VERSION request',
    );
  });

  test('what somebody wrote is no event', () {
    expect(_one(const MessageKindPrivmsg(), 'hi'), isNull);
    expect(_one(const MessageKindNotice(), 'hi'), isNull);
    expect(_one(const MessageKindCtcp(command: 'ACTION'), 'waves'), isNull);
  });

  test('a run of visits says how it ended', () {
    ChatMessage event(MessageKind kind, [String nick = 'ada']) =>
        demoMessage(nick, 'x.example y.example', kind: kind, historical: true);
    final join = event(const MessageKindJoin(netjoin: false));
    final quit = event(const MessageKindQuit(netsplit: false));
    expect(_text([join, quit]), 'ada joined and left');
    expect(_text([quit, join]), 'ada reconnected (1 time)');
    expect(_text([quit, join, quit, join]), 'ada reconnected (2 times)');
    expect(_text([quit, quit]), 'ada quit (x.example y.example)');
    expect(
      _text([
        for (final nick in ['ada', 'iris', 'ada'])
          event(const MessageKindQuit(netsplit: true), nick),
      ]),
      '2 people quit (x.example y.example)',
    );
    expect(
      _text([
        for (final nick in ['ada', 'iris'])
          event(const MessageKindJoin(netjoin: true), nick),
      ]),
      '2 people came back',
    );
  });

  test('text from the network loses its codes and stays on one line', () {
    expect(
      _one(const MessageKindTopic(), '\x02\x0304red\x0f\ntea \u202e'),
      'ada changed the topic to: red tea',
    );
  });
}
