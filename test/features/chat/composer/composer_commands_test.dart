import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/composer/typed_command.dart';

import 'composer_fixture.dart';

Future<ComposerFixture> _start(
  WidgetTester tester, {
  String chat = '#garden',
}) async {
  final it = await ComposerFixture.start(tester);
  await it.show(chat: chat);
  await it.focus();
  return it;
}

extension on ComposerFixture {
  /// Types a line, sends it and returns what the engine got for it.
  Future<List<Map<String, dynamic>>> run(
    WidgetTester tester,
    String line,
  ) async {
    final before = commands.length;
    await keyboardSays(line);
    await tester.tap(sendButton);
    await tester.pump();
    return [
      for (final command in commands.skip(before))
        command.toJson()
          ..remove('id')
          ..removeWhere((_, value) => value == null),
    ];
  }
}

RawMessage _line(String command, List<String> params) =>
    RawMessage(tags: const [], command: command, params: params);

void main() {
  testWidgets('/whois opens a profile', (tester) async {
    final it = await _start(tester);
    expect(await it.run(tester, '/whois bob irc.example.org'), isEmpty);
    expect(it.lookedUp, ['bob']);
  });

  for (final (line, expected) in [
    (
      '/Me waves\nand sits',
      [
        {
          'type': 'send',
          'target': '#garden',
          'text': 'waves\nand sits',
          'kind': 'action',
        },
      ],
    ),
    (
      '/privmsg bob :hi  there\nyou',
      [
        {'type': 'send', 'target': 'bob', 'text': 'hi  there\nyou'},
      ],
    ),
    (
      ' /MSG bob hi  there\nyou',
      [
        {'type': 'send', 'target': 'bob', 'text': 'hi  there\nyou'},
      ],
    ),
    (
      '/whisper bob psst',
      [
        {'type': 'send', 'target': 'bob', 'text': 'psst', 'context': '#garden'},
      ],
    ),
    (
      '/join #a,#b key',
      [
        {'type': 'join', 'channel': '#a', 'key': 'key'},
        {'type': 'join', 'channel': '#b'},
      ],
    ),
    (
      '/part',
      [
        {'type': 'part', 'channel': '#garden'},
      ],
    ),
    (
      '/part see you',
      [
        {'type': 'part', 'channel': '#garden', 'reason': 'see you'},
      ],
    ),
    (
      '/part #b see\nyou',
      [
        {'type': 'part', 'channel': '#b', 'reason': 'see you'},
      ],
    ),
    (
      '/nick ada2',
      [
        {'type': 'set_nick', 'nick': 'ada2'},
      ],
    ),
    (
      '/away at lunch',
      [
        {'type': 'set_away', 'message': 'at lunch'},
      ],
    ),
    (
      '/back',
      [
        {'type': 'set_away'},
      ],
    ),
    (
      '/topic #garden :new  beans\nQUIT',
      [
        {'type': 'send_raw_line', 'line': 'topic #garden :new  beans QUIT'},
      ],
    ),
    (
      '/raw PING x',
      [
        {'type': 'send_raw_line', 'line': 'PING x'},
      ],
    ),
  ]) {
    testWidgets('runs $line', (tester) async {
      final it = await _start(tester);
      expect(await it.run(tester, line), expected);
      expect(it.text, isEmpty);
    });
  }

  for (final (line, notice) in [
    ('/me', 'Add a text after /me'),
    ('/msg', 'Add a nick after /msg'),
    ('/msg bob', 'Add a text after /msg'),
    ('/join', 'Add a channel after /join'),
    ('/nick ', 'Add a nick after /nick'),
    ('/whois', 'Add a nick after /whois'),
  ]) {
    testWidgets('says what $line needs', (tester) async {
      final it = await _start(tester);
      expect(await it.run(tester, line), isEmpty);
      expect(find.text(notice), findsOne);
      expect(it.text, line);
      await it.keyboardSays('$line b');
      expect(find.text(notice), findsNothing);
    });
  }

  testWidgets('needs a channel to leave in a private chat', (tester) async {
    final it = await _start(tester, chat: 'bob');
    expect(await it.run(tester, '/part'), isEmpty);
    expect(find.text('Add a channel after /part'), findsOne);
  });

  testWidgets('runs a command where we may not write', (tester) async {
    final it = await _start(tester);
    await it.know(targets: []);
    expect(await it.run(tester, '/me waves'), isEmpty);
    expect(it.text, '/me waves');
    expect(await it.run(tester, '/join #garden'), hasLength(1));
    await it.know(phase: .disconnected);
    expect(await it.run(tester, '/join #garden'), isEmpty);
    expect(it.text, '/join #garden');
  });

  group('the chat a command leads to', () {
    testWidgets('opens once we are in it', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/join #New');
      expect(it.opened, isEmpty);
      for (final channel in ['#other', '#new', '#new']) {
        await it.tell(
          ObbyEventModelChanged(
            change: ModelChangeChannelJoined(channel: channel),
          ),
        );
      }
      expect(it.opened, ['#new']);
    });

    testWidgets('opens when the message is there', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/msg bob hi');
      expect(it.opened, isEmpty);
      await it.tell(ObbyEventSendConfirmed(id: it.sent.single.id));
      expect(it.opened, ['bob']);
    });

    testWidgets('stays closed while we write here', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/msg bob hi');
      await it.keyboardSays('and');
      await it.tell(ObbyEventSendConfirmed(id: it.sent.single.id));
      expect(it.opened, isEmpty);
    });

    testWidgets('stays closed for a whisper', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/whisper bob hi');
      await it.tell(ObbyEventSendConfirmed(id: it.sent.single.id));
      expect(it.opened, isEmpty);
    });
  });

  group('a refusal', () {
    testWidgets('brings the command back with the reason', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/nick bob');
      await it.tell(
        ObbyEventRawLine(
          message: _line('433', ['ada', 'bob', 'Nickname is in use']),
        ),
      );
      expect(find.text('bob: Nickname is in use'), findsOne);
      expect(it.text, '/nick bob');
    });

    testWidgets('leaves what we typed since', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/nick bob');
      await it.keyboardSays('hello');
      await it.tell(
        const ObbyEventServerReply(
          severity: .fail,
          command: 'NICK',
          code: 'NICKNAME_RESERVED',
          context: [],
          text: 'It is taken',
        ),
      );
      expect(find.text('It is taken'), findsOne);
      expect(it.text, 'hello');
    });

    testWidgets('never brings a password back', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/oper ada hunter2');
      await it.tell(
        ObbyEventRawLine(message: _line('464', ['ada', 'Password incorrect'])),
      );
      expect(find.text('Password incorrect'), findsOne);
      expect(it.text, isEmpty);
    });

    testWidgets('of another name leaves the command gone', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/topic #garden Welcome');
      await it.tell(
        ObbyEventRawLine(message: _line('401', ['ada', 'zed', 'No such nick'])),
      );
      expect(it.text, isEmpty);
      expect(find.text('zed: No such nick'), findsOne);
      await it.tell(
        ObbyEventRawLine(
          message: _line('482', ['ada', '#Garden', 'Not an operator']),
        ),
      );
      expect(it.text, '/topic #garden Welcome');
    });

    testWidgets('of a private message leaves what we typed since', (
      tester,
    ) async {
      final it = await _start(tester);
      await it.run(tester, '/msg bob hi');
      await it.keyboardSays('hello channel');
      await it.tell(
        ObbyEventSendFailed(
          id: it.sent.single.id,
          reason: const SendFailureUnanswered(),
        ),
      );
      expect(it.text, 'hello channel');
    });

    testWidgets('of a message with a password never brings it back', (
      tester,
    ) async {
      final it = await _start(tester);
      await it.run(tester, '/msg NickServ identify hunter2');
      await it.tell(
        ObbyEventSendFailed(
          id: it.sent.single.id,
          reason: const SendFailureRefused(code: '401', text: 'No such nick'),
        ),
      );
      expect(find.text('No such nick'), findsOne);
      expect(it.text, isEmpty);
    });

    testWidgets('of something else is not ours', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/nick bob');
      await it.tell(
        const ObbyEventCommandRefused(
          command: 'fetch_metadata',
          reason: RefusalTooLong(),
        ),
      );
      expect(it.text, isEmpty);
      await tester.pump(const Duration(seconds: 11));
      await it.tell(
        ObbyEventRawLine(message: _line('433', ['ada', 'bob', 'In use'])),
      );
      expect(find.text('bob: In use'), findsNothing);
      expect(it.text, isEmpty);
    });

    testWidgets('of a private message elsewhere shows here', (tester) async {
      final it = await _start(tester);
      await it.run(tester, '/msg bob hi');
      await it.tell(
        ObbyEventSendFailed(
          id: it.sent.single.id,
          reason: const SendFailureRefused(code: '401', text: 'No such nick'),
        ),
      );
      expect(find.text('No such nick'), findsOne);
      expect(it.text, '/msg bob hi');
    });
  });

  group('an answer to a whisper', () {
    testWidgets('stays between the two', (tester) async {
      final it = await _start(tester);
      for (final message in [
        messageOf('bob', 'psst', context: '#garden', recipient: 'ada'),
        messageOf(
          'ada',
          'psst',
          context: '#garden',
          recipient: 'bob',
          own: true,
        ),
      ]) {
        it.answering.value = message;
        await tester.pump();
        expect(find.text('Message bob'), findsOne);
        for (final line in ['yes', '/me nods']) {
          it.answering.value = message;
          await it.run(tester, line);
          expect(it.sent.last.target, 'bob');
          expect(it.sent.last.context, '#garden');
        }
      }
    });

    testWidgets('for the operators goes to them', (tester) async {
      final it = await _start(tester);
      it.answering.value = messageOf('bob', 'ban?', recipient: '@#garden');
      await tester.pump();
      await it.run(tester, 'no');
      expect(it.sent.single.target, '@#garden');
      expect(it.sent.single.context, isNull);
    });
  });

  testWidgets('a message says that we are back', (tester) async {
    final it = await _start(tester);
    await it.know(away: 'lunch');
    await it.run(tester, '/msg bob hi');
    expect(it.commands.whereType<CommandSetAway>(), isEmpty);
    await it.run(tester, 'hello');
    expect(it.commands.last, isA<CommandSetAway>());
  });

  testWidgets('no operator password goes over an open link', (tester) async {
    final it = await _start(tester);
    await it.set(Setting.isSecure, false, server: server);
    it.session.setUp();
    await it.know();
    for (final line in [
      '/oper ada x',
      '/OPER ada x',
      '/quote OPER ada x',
      '/raw @tag=a :me oper ada x',
      '\x02/oper ada x',
      '/\x02oper ada x',
      '/o\x02per ada x',
      '/quote \x02OPER ada x',
      '/quote PING x\nOPER ada x',
      '/raw /oper ada x',
      '/quote quote oper ada x',
      '/oper@bot ada x',
      '/quote o\u00adper ada x',
      '/o\u200bper ada x',
    ]) {
      expect(await it.run(tester, line), isEmpty, reason: line);
      expect(
        find.textContaining('Encrypt the connection first'),
        findsOneWidget,
      );
      expect(it.text, line);
    }
    await it.set(Setting.isSecure, true, server: server);
    it.session.setUp();
    await it.know();
    expect(await it.run(tester, '/oper ada x'), hasLength(1));
  });

  testWidgets('no operator password goes over an open link in bold', (
    tester,
  ) async {
    final it = await _start(tester);
    await it.set(Setting.isSecure, false, server: server);
    await it.know();
    Future<Iterable<String>> runBold(String line) async {
      final before = it.commands.length;
      await tester.sendKeyDownEvent(.controlLeft);
      await tester.sendKeyEvent(.keyB);
      await tester.sendKeyUpEvent(.controlLeft);
      await it.keyboardSays(line);
      await tester.tap(it.sendButton);
      await tester.pump();
      return it.commands
          .skip(before)
          .map((command) => '${command.toJson()['line']}');
    }

    expect(await runBold('/oper ada x'), isEmpty);
    expect(find.textContaining('Encrypt the connection first'), findsOne);
    await it.set(Setting.isSecure, true, server: server);
    await it.know();
    await it.keyboardSays('');
    expect(await runBold('/oper ada x'), ['oper ada x']);
    expect(await runBold('/quote OPER ada x'), ['OPER ada x']);
    expect(await it.run(tester, '/\x02join #beans key\x0f'), [
      {'type': 'join', 'channel': '#beans', 'key': 'key'},
    ]);
    expect(await it.run(tester, '/msg\x02 bob\x0f \x02hi\x0f'), [
      {'type': 'send', 'target': 'bob', 'text': '\x02hi\x0f'},
    ]);
  });

  testWidgets('no line of our own takes a text to an encrypted chat', (
    tester,
  ) async {
    final it = await _start(tester);
    Future<void> know(EncryptionState encryption) => it.know(
      targets: [
        targetOf('#garden'),
        targetOf('Bob', encryption: encryption),
      ],
    );
    await know(
      const EncryptionStateEstablished(verified: false, peerClosed: false),
    );
    const notice = 'Notices cannot be encrypted';
    const command = 'This command cannot be encrypted';
    for (final (line, text) in [
      ('/notice bob secret', notice),
      ('/notice tom,@bob secret', notice),
      ('/cnotice bob #garden secret', notice),
      ('/quote @a=b :me NOTICE bob :secret', notice),
      ('/quote PRIVMSG bob :secret', command),
      ('/quote privmsg tom,bob!u@h :secret', command),
      ('/cprivmsg bob #garden :secret', command),
      ('/mgs bob secret', command),
      ('/ms send bob secret', command),
      ('/quote REDACT bob id secret', command),
      ('/quote quote PRIVMSG bob secret', command),
    ]) {
      expect(await it.run(tester, line), isEmpty, reason: line);
      expect(find.text(text), findsOneWidget, reason: line);
      expect(it.text, line);
    }
    for (final line in [
      '/notice #garden bob is here',
      '/quote PRIVMSG #garden :bob is here',
      '/kick #garden bob spam',
      '/invite bob #garden',
      '/mode #garden +o bob',
      '/userip bob',
    ]) {
      expect(await it.run(tester, line), hasLength(1), reason: line);
    }
    await know(const EncryptionStateNone());
    expect(await it.run(tester, '/notice bob hello'), hasLength(1));
    expect(await it.run(tester, '/quote PRIVMSG bob :hello'), hasLength(1));
  });

  testWidgets('a channel or a word with oper in it is no login', (
    tester,
  ) async {
    final it = await _start(tester);
    await it.set(Setting.isSecure, false, server: server);
    await it.know();
    for (final line in [
      '/mode #oper +o bob',
      '/quote PING operations',
      '/topic #musik Oper am Samstag',
      '/kick bob oper abuse',
      '/mode #x +b *!oper@*',
      '/whowas oper',
      '/list *oper*',
      '/quote :me TOPIC #musik :Die Oper',
      '/notice #garden the oper is here',
    ]) {
      expect(await it.run(tester, line), hasLength(1), reason: line);
    }
  });

  test('knows a line that can hold a password', () {
    for (final line in [
      '/oper ada x',
      ' /PASS x',
      '/msg NickServ help',
      '/msg Q@CServe.quakenet.org AUTH ada x',
      '/msg bob identify x',
      '/ns identify x',
      '/cs identify #garden x',
      '/authserv auth ada x',
      '/quote OPER ada x',
      '/join #garden key',
      '/j #garden key',
      '/mode #garden +k key',
      '/samode #garden +k key',
      '/vhost me x',
      '/verify ada 123456',
      '/2fa disable totp 123456',
      '/msg q newpass a b',
      '/msg *sasl set me x',
      '/nick ada x',
      '/whisper NickServ x',
      'identify x',
      'nickserv identify x',
      'hello\n/oper ada x',
      'hello\n/2fa disable x',
      '//oper ada x',
      r'\/oper ada x',
      '/me oper ada x',
      '/me /oper ada x',
      '/msg irc.example.org :oper ada x',
      '/msg bob /oper ada x',
      '/notice bob oper ada x',
    ]) {
      expect(canHoldSecret(line), isTrue, reason: line);
    }
    for (final line in [
      '/join #garden',
      '/msg bob hello',
      '/me passes the salt',
      '/me operates the mill',
      '/msg bob ask an oper',
      '/privmsg bob :hello',
      '/topic #garden new beans',
      '/part #garden see you',
      '/nick ada',
      '/away at lunch',
      '/back',
      'we observe birds',
      'hello',
    ]) {
      expect(canHoldSecret(line), isFalse, reason: line);
    }
  });
}
