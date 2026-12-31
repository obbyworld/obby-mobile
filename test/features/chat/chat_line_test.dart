import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';

import '../../../tool/demo/messages.dart';

List<ChatLine> _lines(
  List<ChatMessage> messages, {
  bool Function(ChatMessage)? hides,
}) => linesOf(
  demoSaved(messages),
  fold: (nick) => nick.toLowerCase(),
  hides: hides ?? (_) => false,
);

List<bool> _starts(List<ChatMessage> messages) => [
  for (final line in _lines(messages)) line.startsGroup,
];

ChatMessage _event(
  String nick,
  MessageKind kind, {
  String text = '',
  bool historical = true,
}) => demoMessage(nick, text, kind: kind, historical: historical);

const _join = MessageKindJoin(netjoin: false);
const _part = MessageKindPart();
const _quit = MessageKindQuit(netsplit: false);

void main() {
  group('a message says who wrote it again', () {
    final first = demoMessage('ada', 'one');
    final cases = {
      'after another person': demoMessage('iris', 'two'),
      'after more than five minutes': demoMessage(
        'ada',
        'two',
        after: const Duration(minutes: 5, seconds: 1),
      ),
      'when it is a notice': demoMessage(
        'ada',
        'two',
        kind: const MessageKindNotice(),
      ),
      'when it is an action': demoMessage(
        'ada',
        'two',
        kind: const MessageKindCtcp(command: 'ACTION'),
      ),
      'when it is a whisper': demoMessage(
        'ada',
        'two',
        context: '#general',
        recipient: 'maya',
      ),
      'when only operators see it': demoMessage(
        'ada',
        'two',
        recipient: '@#general',
      ),
      'when it came without encryption': demoMessage(
        'ada',
        'two',
        encryption: const MessageEncryptionUnprotected(),
      ),
      'when the nick has another account': demoMessage(
        'ada',
        'two',
        account: 'mallory',
      ),
    };
    for (final MapEntry(key: name, value: second) in cases.entries) {
      test(name, () => expect(_starts([first, second]), [true, true]));
    }

    test('on another day', () {
      const nearMidnight = Duration(hours: 14, minutes: 29);
      expect(
        _starts([
          demoMessage('ada', 'one', after: nearMidnight),
          demoMessage(
            'ada',
            'two',
            after: nearMidnight + const Duration(minutes: 2),
          ),
        ]),
        [true, true],
      );
    });

    test('after an event', () {
      expect(_starts([first, _event('iris', _join), first]).last, isTrue);
    });
  });

  test('a message joins the one above from the same person', () {
    expect(
      _starts([
        demoMessage('ada', 'one'),
        demoMessage('Ada', 'two', after: const Duration(minutes: 5)),
      ]),
      [true, false],
    );
  });

  group('coming and going', () {
    test('of one person in the past is one line', () {
      final lines = _lines([
        _event('ada', _join),
        _event('ada', _quit),
        _event('ada', _join),
      ]);
      expect(lines.single.saved, hasLength(3));
      expect(lines.single.id, 2);
    });

    test('that happens now stays apart', () {
      expect(
        _lines([_event('ada', _join), _event('ada', _part, historical: false)]),
        hasLength(2),
      );
    });

    test('of two people stays apart', () {
      expect(
        _lines([_event('ada', _join), _event('iris', _join)]),
        hasLength(2),
      );
    });

    test('when servers lose each other is one line for all', () {
      const people = ['ada', 'iris', 'theo'];
      ChatMessage event(String nick, MessageKind kind, [String text = '']) =>
          _event(nick, kind, text: text, historical: false);
      final lines = _lines([
        for (final nick in people)
          event(nick, const MessageKindQuit(netsplit: true), 'hub leaf'),
        event('mila', const MessageKindQuit(netsplit: true), 'hub other'),
        event('mila', _quit, 'hub other'),
        event('mila', _join),
        for (final nick in people)
          event(nick, const MessageKindJoin(netjoin: true)),
      ]);
      expect([for (final line in lines) line.saved.length], [3, 1, 1, 1, 3]);
    });
  });

  test('a hidden message leaves no trace', () {
    final lines = _lines([
      demoMessage('ada', 'one'),
      _event('iris', _join),
      demoMessage('ada', 'two'),
    ], hides: (message) => message.kind is MessageKindJoin);
    expect([for (final line in lines) line.startsGroup], [true, false]);
  });

  test('a reply holds its message when we have it', () {
    final original = demoMessage('ada', 'one', msgid: 'a');
    final lines = _lines([
      original,
      demoMessage('iris', 'two', replyTo: 'a'),
      demoMessage('iris', 'three', replyTo: 'gone'),
    ]);
    expect(lines[1].repliedTo, same(original));
    expect(lines[2].repliedTo, isNull);
  });

  test('a line changes when its message does, and only then', () {
    final messages = [demoMessage('ada', 'one'), demoMessage('ada', 'two')];
    expect(_lines(messages), _lines(messages));
    final readAgain = [demoMessage('ada', 'one'), demoMessage('ada', 'two')];
    expect(_lines(readAgain), _lines(messages));
    final edited = [messages.first, demoMessage('ada', 'three')];
    expect(_lines(edited).first, _lines(messages).first);
    expect(_lines(edited).last, isNot(_lines(messages).last));
  });

  test('five thousand visits of one person are one line', () {
    final messages = [
      for (var i = 0; i < 5000; i++) _event('ada', i.isEven ? _join : _quit),
    ];
    expect(_lines(messages), hasLength(1));
  });
}
