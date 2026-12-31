import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/features/chat/composer/bot_form.dart';
import 'package:obby_mobile/features/chat/composer/sent_texts.dart';

import 'composer_fixture.dart';

BotCommand _command(
  String name, {
  List<BotOption> options = const [],
  bool public = true,
  bool private = false,
  bool pm = false,
}) => BotCommand(
  name: name,
  description: 'What $name does',
  public: public,
  private: private,
  pm: pm,
  options: options,
);

BotOption _option(
  String name, {
  BotOptionKind kind = .text,
  bool required = false,
  List<String> choices = const [],
}) => BotOption(name: name, kind: kind, required: required, choices: choices);

Bot _bot(String nick, List<BotCommand> commands) =>
    Bot(nick: nick, network: false, fromConfig: false, commands: commands);

final Bot _dice = _bot('dice', [
  _command('ping'),
  _command(
    'roll',
    private: true,
    options: [
      _option('note'),
      _option('sides', kind: .integer, required: true),
      _option('mode', choices: ['fair', 'loaded']),
    ],
  ),
  _command('tell', options: [_option('to', kind: .user, required: true)]),
  _command('stats', public: false, pm: true),
  _command('topic', options: [_option('text')]),
  _command('me'),
]);

final Bot _bank = _bot('bank', [
  _command('ping'),
  _command(
    'pay',
    private: true,
    options: [
      _option('amount', kind: .number, required: true),
      _option('pin', kind: .password, required: true),
    ],
  ),
]);

Future<ComposerFixture> _start(
  WidgetTester tester, {
  String chat = '#garden',
}) async {
  final it = await ComposerFixture.start(tester);
  it.members = [memberOf('ada'), memberOf('Dice'), memberOf('bank')];
  await it.know(
    bots: [
      _dice,
      _bank,
      _bot('far', [_command('away_game')]),
    ],
    commands: ['TOPIC'],
  );
  await it.show(chat: chat);
  await it.focus();
  return it;
}

final Finder _fields = find.descendant(
  of: find.byType(BotForm),
  matching: find.byType(EditableText),
);

extension on ComposerFixture {
  List<Map<String, dynamic>> get runs => [
    for (final command in commands.whereType<CommandRunBotCommand>())
      command.toJson()..remove('type'),
  ];

  /// Types into the main field and waits for the members.
  Future<void> says(String text) async {
    await keyboardSays('/');
    await hearFromEngine();
    await keyboardSays(text);
    await hearFromEngine();
  }

  Future<void> refuse(Refusal reason) =>
      tell(ObbyEventCommandRefused(command: 'run_bot_command', reason: reason));
}

void main() {
  testWidgets('offers the commands of the bots in the channel', (tester) async {
    final it = await _start(tester);
    await it.says('/ro');
    expect(find.text('/roll'), findsOne);
    expect(find.text('What roll does'), findsOne);
    await it.says('/pin');
    expect(find.text('/ping'), findsOne);
    expect(find.text('/ping@bank'), findsOne);
    await it.says('/top');
    expect(find.text('/topic'), findsOne);
    expect(find.text('/topic@dice'), findsOne);
    await it.says('/away');
    expect(find.text('/away_game'), findsNothing);
    await it.says('/sta');
    expect(find.text('/stats'), findsNothing);
  });

  testWidgets('writes a command that was picked elsewhere', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('see you soon');
    it.line.value = (chat: '#other', text: '/ping@dice ');
    await it.hearFromEngine();
    expect(it.text, 'see you soon');

    it.line.value = (chat: '#Garden', text: '/ping@dice ');
    await it.hearFromEngine();
    expect(it.line.value, isNull);
    expect(it.text, '/ping@dice ');
    await tester.tap(it.sendButton);
    await it.hearFromEngine();
    expect(it.runs.single, containsPair('name', 'ping'));

    // It takes the place of a form, and what was written comes back.
    it.line.value = (chat: '#garden', text: '/tell@dice ');
    await it.hearFromEngine();
    expect(_fields, findsOne);
    it.line.value = (chat: '#garden', text: '/roll@dice ');
    await it.hearFromEngine();
    expect(_fields, findsExactly(3));
    expect(SentTexts.of(it.session, '#garden'), contains('see you soon'));
  });

  testWidgets('offers a command that comes while we type', (tester) async {
    final it = await _start(tester);
    await it.know(bots: [_bot('dice', [])]);
    await it.says('/ro');
    expect(find.text('/roll'), findsNothing);
    await it.know(bots: [_dice]);
    expect(find.text('/roll'), findsOne);
  });

  testWidgets('helps again after a word that came back', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('hello');
    await tester.tap(it.sendButton);
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, 'hello');
    await it.keyboardSays('');
    await it.says('/ro');
    expect(find.text('/roll'), findsOne);
  });

  testWidgets('waits while the chat with its bot gets encrypted', (
    tester,
  ) async {
    final it = await _start(tester, chat: 'dice');
    await it.know(
      bots: [
        _bot('dice', [
          _command('stats', pm: true),
          _command('tell', pm: true, options: [_option('text')]),
        ]),
      ],
    );
    void encrypt() => it.session.send(
      const CommandEncryption(nick: 'dice', action: EncryptionActionStart()),
    );
    await it.says('/stats');
    encrypt();
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.text, '/stats');
    await it.says('/tell ');
    await tester.enterText(_fields, 'secret');
    encrypt();
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(find.textContaining('encryption has not started'), findsOne);
    await it.hearFromEngine();
    expect(it.runs, isEmpty);
    expect(_fields, findsOne);
    it.session.giveUpEncrypting('dice');
    await tester.tap(it.sendButton);
    while (it.runs.isEmpty) {
      await it.hearFromEngine();
    }
    expect(it.runs.single['name'], 'tell');
  });

  testWidgets('says that a bot command cannot be encrypted', (tester) async {
    final it = await _start(tester, chat: 'dice');
    await it.know(
      bots: [
        _bot('dice', [
          _command('stats', pm: true),
          _command('tell', pm: true, options: [_option('text')]),
        ]),
      ],
      targets: [
        targetOf(
          'Dice',
          encryption: const EncryptionStateEstablished(
            verified: true,
            peerClosed: false,
          ),
        ),
      ],
    );
    await it.says('/stats');
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(find.text('Bot commands cannot be encrypted'), findsOne);
    expect(it.text, '/stats');
    await it.says('/tell ');
    await tester.enterText(_fields, 'secret');
    await tester.pump();
    expect(find.text('Bot commands cannot be encrypted'), findsNothing);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(find.text('Bot commands cannot be encrypted'), findsOne);
    expect(find.text('secret'), findsOne);
    expect(it.runs, isEmpty);

    await it.know(targets: [targetOf('Dice')]);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.runs, hasLength(1));
    expect(_fields, findsNothing);
    await it.tell(
      const ObbyEventMessageWithheld(
        nick: 'dice',
        text: '',
        reason: WithheldReason.notEncryptable,
      ),
    );
    await tester.pump();
    expect(find.text('Bot commands cannot be encrypted'), findsOne);
    expect(find.text('secret'), findsOne);
  });

  testWidgets('keeps a password from a bot whose chat gets encrypted', (
    tester,
  ) async {
    final it = await _start(tester);
    it.session.send(
      const CommandEncryption(nick: 'bank', action: EncryptionActionStart()),
    );
    await it.says('/pay ');
    await tester.enterText(_fields.first, '5');
    await tester.enterText(_fields.last, '1234');
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(find.textContaining('encryption has not started'), findsOne);
    await it.hearFromEngine();
    expect(it.runs, isEmpty);
    expect(_fields, findsExactly(2));
  });

  testWidgets('offers a private chat what its bot does there', (tester) async {
    final it = await _start(tester, chat: 'dice');
    await it.says('/stat');
    await tester.tap(find.text('/stats'));
    await tester.pump();
    await tester.tap(it.sendButton);
    expect(it.runs.single['target'], 'dice');
    await it.says('/pi');
    expect(find.text('/ping'), findsNothing);
  });

  testWidgets('runs a command that needs nothing', (tester) async {
    final it = await _start(tester);
    for (final line in ['/PING', '/ping@bank']) {
      await it.says(line);
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.text, isEmpty);
    }
    expect(it.runs, [
      for (final bot in ['dice', 'bank'])
        {
          'target': '#garden',
          'bot': bot,
          'name': 'ping',
          'options': <String, String>{},
          'private': false,
        },
    ]);
  });

  testWidgets('leaves names of ours and of the server alone', (tester) async {
    final it = await _start(tester);
    await it.says('/topic #garden');
    expect(_fields, findsNothing);
    await tester.tap(it.sendButton);
    expect(it.commands.last, isA<CommandSendRawLine>());
    await tester.pump();
    await it.says('/me@dice');
    await tester.tap(it.sendButton);
    expect(it.runs.single['name'], 'me');
  });

  group('a command with options', () {
    testWidgets('has a field for each, the needed ones first', (tester) async {
      final it = await _start(tester);
      await it.says('/roll ');
      expect(it.field, findsNWidgets(3));
      expect(_fields, findsNWidgets(3));
      final labels = [
        for (final name in ['sides', 'note (optional)', 'mode (optional)'])
          tester.getTopLeft(find.text(name)).dy,
      ];
      expect(labels, [...labels]..sort());
      expect(
        tester.widget<EditableText>(_fields.first).focusNode.hasFocus,
        isTrue,
      );
      expect(it.typing, isEmpty);
    });

    testWidgets('takes what was typed or pasted after it', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20 for luck and more');
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.tap(it.sendButton);
      await tester.pumpAndSettle();
      expect(it.runs.single, {
        'target': '#garden',
        'bot': 'dice',
        'name': 'roll',
        'options': {'sides': '20', 'note': 'for', 'mode': 'luck and more'},
        'private': true,
      });
      expect(it.text, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.sendKeyEvent(.arrowUp);
      expect(it.text, '/roll 20 for luck and more');
      await tester.pump();
      await tester.tap(it.sendButton);
      await tester.pump();
      await tester.tap(it.sendButton);
      expect(it.runs.last['options'], it.runs.first['options']);
    });

    testWidgets('does not run without what it needs', (tester) async {
      final it = await _start(tester);
      await it.says('/roll ');
      await tester.sendKeyEvent(.enter);
      await tester.pump();
      expect(it.runs, isEmpty);
      expect(find.text('Fill this in'), findsOne);
      await tester.enterText(_fields.first, 'six');
      await tester.pump();
      expect(find.text('Fill this in'), findsNothing);
      await tester.sendKeyEvent(.enter);
      await tester.pump();
      expect(it.runs, hasLength(1));
      await it.refuse(
        const RefusalBotOption(option: 'sides', problem: .notInteger),
      );
      expect(find.text('Enter a whole number'), findsOne);
      expect(find.text('six'), findsOne);
    });

    testWidgets('is refused as a whole above its fields', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 6');
      await tester.tap(it.sendButton);
      await tester.pump();
      await it.refuse(const RefusalUnknownBotCommand());
      expect(find.text('The bot does not offer this here'), findsOne);
      expect(find.text('6'), findsOne);
      await tester.tap(it.sendButton);
      await tester.pumpAndSettle();
      await it.keyboardSays('hello');
      await it.refuse(const RefusalUnknownBotCommand());
      expect(find.text('The bot does not offer this here'), findsOne);
      expect(it.text, 'hello');
    });

    testWidgets('lets us pick', (tester) async {
      final it = await _start(tester);
      await it.says('/tell ');
      await tester.enterText(_fields.first, 'ba');
      await tester.pumpAndSettle();
      await tester.tap(find.text('bank'));
      await tester.pumpAndSettle();
      await tester.tap(it.sendButton);
      expect(it.runs.single['options'], {'to': 'bank'});
    });

    testWidgets('leaves an empty choice empty', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20 luck');
      expect(find.text('loaded'), findsOne);
      await tester.sendKeyEvent(.enter);
      await tester.pumpAndSettle();
      expect(it.runs.single['options'], {'sides': '20', 'note': 'luck'});
      await it.says('/roll 20 luck');
      await tester.sendKeyEvent(.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(.enter);
      await tester.pumpAndSettle();
      expect(it.runs, hasLength(1));
      await tester.sendKeyEvent(.enter);
      await tester.pumpAndSettle();
      expect(it.runs.last['options'], {
        'sides': '20',
        'note': 'luck',
        'mode': 'loaded',
      });
    });

    testWidgets('gives the words back when it is cancelled', (tester) async {
      final it = await _start(tester);
      for (final cancel in [
        () => tester.tap(find.byTooltip('Cancel the command')),
        () => tester.sendKeyEvent(.escape),
      ]) {
        await it.says('/roll 20 luck');
        await cancel();
        await tester.pumpAndSettle();
        expect(it.text, '/roll 20 luck');
        expect(_fields, findsNothing);
        expect(tester.testTextInput.isVisible, isTrue);
        await it.keyboardSays('');
      }
    });

    testWidgets('stays closed after it was left', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20 luck');
      await tester.sendKeyEvent(.escape);
      await tester.pumpAndSettle();
      await it.keyboardSays('/roll 20 luc');
      expect(_fields, findsNothing);
      expect(it.text, '/roll 20 luc');
      await it.keyboardSays('/rol');
      await it.keyboardSays('/roll ');
      expect(_fields, findsNWidgets(3));
    });

    testWidgets('keeps every word at its option', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20');
      const note = r'say "hi" \ to all';
      await tester.enterText(_fields.at(1), note);
      await tester.enterText(_fields.at(2), 'fair');
      await tester.pump();
      for (final words in [note, '']) {
        await tester.enterText(_fields.at(1), words);
        await it.show(chat: 'bob');
        await it.show();
        await it.focus();
        await tester.tap(it.sendButton);
        await tester.pump();
        final [sides, second, mode] = [
          for (final field in tester.widgetList<EditableText>(_fields))
            field.controller.text,
        ];
        expect((sides, second, mode), ('20', words, 'fair'));
      }
    });

    testWidgets('a refusal leaves the next one alone', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20');
      await tester.tap(it.sendButton);
      await tester.pumpAndSettle();
      await it.says('/tell ada');
      await it.refuse(const RefusalUnknownBotCommand());
      expect(find.text('ada'), findsOne);
      expect(find.text('The bot does not offer this here'), findsOne);
    });

    testWidgets('goes back a field with Backspace', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 5');
      expect(
        tester.widget<EditableText>(_fields.at(1)).focusNode.hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(.backspace);
      await tester.pump();
      expect(
        tester.widget<EditableText>(_fields.first).focusNode.hasFocus,
        isTrue,
      );
    });

    testWidgets('comes back with its chat', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20 luck');
      await it.show(chat: 'bob');
      await it.show();
      expect(it.text, '/roll 20 luck');
    });

    testWidgets('stays open when its chat gets a new name', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20');
      await tester.enterText(_fields.at(1), 'luck');
      await it.renameChannel('#garden', '#park');
      expect(_fields, findsNWidgets(3));
      expect(it.drafts.read(server, '#park').text, '/roll 20 luck');
      await tester.tap(it.sendButton);
      expect(it.runs.single['target'], '#park');
      expect(it.runs.single['options'], {'sides': '20', 'note': 'luck'});
      await tester.pumpAndSettle();
      expect(it.text, isEmpty);
    });

    testWidgets('stays before a text that waits under the new name', (
      tester,
    ) async {
      final it = await _start(tester);
      it.drafts.hold(server, '#park', const Draft(text: 'before'));
      await it.says('/roll 20 luck');
      await it.renameChannel('#garden', '#park');
      await tester.pumpAndSettle();
      expect(_fields, findsWidgets);
      expect(it.drafts.read(server, '#park').later, 'before');
      await tester.sendKeyEvent(.escape);
      await tester.pumpAndSettle();
      expect(_fields, findsNothing);
      expect(it.text, '/roll 20 luck');
      expect(it.drafts.read(server, '#park').later, 'before');
      await it.hearFromEngine();
      await tester.pumpAndSettle();
    });

    testWidgets('waits for the connection', (tester) async {
      final it = await _start(tester);
      await it.says('/roll 20');
      await it.know(phase: .disconnected, bots: [_dice]);
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.runs, isEmpty);
      expect(find.text('20'), findsOne);
      expect(find.text('Not connected'), findsWidgets);
    });
  });

  testWidgets('a password is hidden and never comes back', (tester) async {
    final it = await _start(tester);
    await it.says('/pay 5 hunter2');
    expect(tester.widget<EditableText>(_fields.at(1)).obscureText, isTrue);
    expect(find.byType(Switch), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(it.drafts.read(server, '#garden').text, '/pay 5');
    await tester.sendKeyEvent(.escape);
    await tester.pumpAndSettle();
    expect(it.text, '/pay 5');
    await tester.pump(const Duration(seconds: 2));
    await tester.sendKeyDownEvent(.control);
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(.keyZ);
      await tester.pump(const Duration(seconds: 1));
      expect(it.text, isNot(contains('hunter2')));
    }
    await tester.sendKeyUpEvent(.control);
    await it.keyboardSays('');
    await it.says('/pay 5 hunter2');
    await tester.tap(it.sendButton);
    await tester.pumpAndSettle();
    expect(it.runs.single['options'], {'amount': '5', 'pin': 'hunter2'});
    await tester.sendKeyEvent(.arrowUp);
    expect(it.text, '/pay 5');
  });

  testWidgets('a password is hidden before the members are known', (
    tester,
  ) async {
    final it = await _start(tester);
    await it.keyboardSays('/pay 5 hunter2');
    expect(tester.widget<EditableText>(_fields.at(1)).obscureText, isTrue);
    await it.hearFromEngine();
  });

  testWidgets('undo never brings back a sent password', (tester) async {
    final it = await _start(tester);
    await it.says('/oper ada hunter2');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(it.sendButton);
    await tester.pump(const Duration(seconds: 1));
    await it.keyboardSays('hello');
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyDownEvent(.control);
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(.keyZ);
      await tester.pump(const Duration(seconds: 1));
      expect(it.text, isNot(contains('hunter2')));
    }
    await tester.sendKeyUpEvent(.control);
  });

  testWidgets('says that only some may write', (tester) async {
    final it = await _start(tester);
    await it.know(targets: [targetOf('#garden', mayWrite: false)]);
    expect(find.text('Only some people can write here'), findsOne);
    await it.keyboardSays('hello');
    await tester.tap(it.sendButton);
    expect(it.sent, isEmpty);
    expect(it.text, 'hello');
  });

  testWidgets('a text from another app waits behind the form', (tester) async {
    final it = await _start(tester);
    await it.keyboardSays('/roll ');
    await tester.pump();
    final sides = find.descendant(
      of: find.byType(BotForm),
      matching: find.byType(TextField),
    );
    await tester.enterText(sides.first, '20');
    void share() => it.drafts.add(
      server,
      '#garden',
      const Draft(text: 'from elsewhere'),
      isKept: true,
    );
    share();
    await it.hearFromEngine();
    expect(find.byType(BotForm), findsOne);
    expect(find.text('20'), findsOne);
    expect(it.drafts.read(server, '#garden').later, 'from elsewhere');
    await tester.tap(it.sendButton);
    await tester.pump();
    await tester.pump();
    expect(find.byType(BotForm), findsNothing);
    expect(it.commands.whereType<CommandRunBotCommand>(), hasLength(1));
    expect(it.text, 'from elsewhere');

    await it.keyboardSays('');
    await it.keyboardSays('/roll ');
    await tester.pump();
    share();
    await it.hearFromEngine();
    await tester.sendKeyEvent(.escape);
    await tester.pump();
    await tester.pump();
    expect(it.text, '/roll');
    await it.keyboardSays('');
    await tester.pump();
    expect(it.text, 'from elsewhere');
  });
}
