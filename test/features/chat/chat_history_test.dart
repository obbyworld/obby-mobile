import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_history.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';

import '../../data/db/history_fixture.dart';
import '../../engine/engine_fixture.dart';
import '../../engine/scripted_server.dart';
import 'history_server.dart';

void main() {
  setUpAll(drawFrames);

  late HistoryServer tea;
  late ScriptedServer server;
  late Phone phone;
  late Session session;

  Future<void> connect({String? offers = HistoryServer.offers}) async {
    tea = HistoryServer();
    server = await ScriptedServer.start(offers: offers, answer: tea.answer);
    phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    session = (await phone.connect())['one']!;
    await session.untilRegistered();
    await session.targets.until((targets) => targets.length == 1);
  }

  Future<ChatHistory> open([MessagePlace? at, String chat = '#tea']) async {
    final reader = TimelineController();
    final history = ChatHistory(session, chat, reader);
    addTearDown(() async {
      history.dispose();
      reader.dispose();
      // What is being read has to end before the database closes.
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    (await history.find(at))();
    return history;
  }

  List<List<String>> textsIn(ChatHistory history) => [
    for (final window in history.windows)
      [
        for (final saved in window.messages)
          if (saved.message.kind is MessageKindPrivmsg) saved.message.text,
      ],
  ];

  List<String> lines(int first, int last) => [
    for (var i = first; i <= last; i++) 'line $i',
  ];

  test('asks the server for what is older until it has no more', () async {
    await connect();
    tea.add(230);
    final history = await open();
    while (history.start == null) {
      expect(await history.loadOlder(), isTrue);
    }
    expect(textsIn(history), [lines(1, 230)]);
    expect(history.start, HistoryStart.beginning);
    expect(history.isAtEnd, isTrue);
  });

  test('shows the saved messages at once, without a server', () async {
    await connect();
    tea.add(150);
    final before = await open();
    while (before.start == null) {
      await before.loadOlder();
    }
    tea.isSilent = true;
    session = (await phone.restart())['one']!;
    final history = await open();
    expect(textsIn(history).single.last, 'line 150');
    expect(await history.loadOlder(), isTrue);
    expect(textsIn(history), [lines(1, 150)]);
  });

  test('a server without history has nothing older', () async {
    await connect(offers: null);
    server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await session.untilSaved('#tea', (texts) => texts.contains('hello'));
    final history = await open();
    while (history.start == null) {
      expect(await history.loadOlder(), isTrue);
    }
    expect(history.start, HistoryStart.unavailable);
    server.clients.single.say(':bob!u@h PRIVMSG #tea :again');
    await soon(() => textsIn(history).single.last == 'again');
    expect(textsIn(history), [
      ['hello', 'again'],
    ]);
  });

  test('a server that refuses its history ends the chat there', () async {
    await connect();
    tea.refuses = true;
    final history = await open();
    while (history.start == null) {
      expect(await history.loadOlder(), isTrue);
    }
    expect(history.start, HistoryStart.unavailable);
  });

  test('a chat can close while something older comes', () async {
    await connect();
    tea.add(1);
    final history = ChatHistory(session, '#tea', TimelineController());
    (await history.find(null))();
    await history.loadOlder();
    // A page that leads nowhere ends the chat, once we have read it.
    tea
      ..add(1)
      ..said.removeAt(0);
    void close() {
      history.removeListener(close);
      scheduleMicrotask(history.dispose);
    }

    history.addListener(close);
    expect(await history.loadOlder(), isTrue);
  });

  test('what we missed is a gap, which closes page by page', () async {
    await connect();
    tea.add(20);
    final history = await open();
    while (history.start == null) {
      await history.loadOlder();
    }
    await server.clients.single.hangUp();
    tea.add(250);
    await soon(() => server.clients.length == 2);
    await soon(() => history.windows.length == 2);
    expect(textsIn(history).first, lines(1, 20));
    expect(textsIn(history).last.last, 'line 270');
    expect(history.isAtEnd, isTrue);
    while (history.windows.length == 2) {
      expect(await history.fill(history.windows.last), isTrue);
    }
    expect(textsIn(history), [lines(1, 270)]);
  });

  test('reads on behind a gap that the server cannot fill', () async {
    await connect();
    tea.add(20);
    final before = await open();
    while (before.start == null) {
      await before.loadOlder();
    }
    await server.clients.single.hangUp();
    tea.add(250);
    await soon(() => before.windows.length == 2);
    tea.refuses = true;
    final history = await open();
    while (history.windows.length == 1) {
      expect(await history.loadOlder(), isTrue);
    }
    expect(textsIn(history).first, lines(1, 20));
  });

  test('reads on over gaps with nothing between them', () async {
    await connect(offers: null);
    server.clients.single.say(':bob!u@h PRIVMSG #tea :hello');
    await session.untilSaved('#tea', (texts) => texts.contains('hello'));
    final chat = (network: networkOf(phone.values, 'one'), target: '#tea');
    final hello = (await phone.disk.read.window(chat)).messages.single.place;
    for (final from in [hello.timeMs + 10, hello.timeMs + 20]) {
      final gap = (fromMs: from, toMs: from + 5);
      await phone.disk.save([], chat: chat, gap: gap);
    }
    await phone.disk.save([said('again', at: hello.timeMs + 30)], chat: chat);

    final fromEnd = await open();
    expect(await fromEnd.loadOlder(), isTrue);
    final fromStart = await open(hello);
    expect(await fromStart.loadNewer(), isTrue);
    for (final history in [fromEnd, fromStart]) {
      expect(textsIn(history), [
        ['hello'],
        ['again'],
      ]);
    }
  });

  test('our messages show at once, and once', () async {
    await connect();
    final history = await open();
    final shown = <String>{};
    final wrong = <String>[];
    history.addListener(() {
      final texts = [
        ...textsIn(history).expand((texts) => texts),
        for (final send in history.sends) (send.command as CommandSend).text,
      ];
      final now = texts.toSet();
      if (texts.length > now.length) wrong.add('twice in $texts');
      if (!now.containsAll(shown)) wrong.add('$shown lost some in $texts');
      shown.addAll(now);
    });
    for (var i = 0; i < 8; i++) {
      session.send(
        CommandSend(id: Session.newId(), target: '#tea', text: 'mine $i'),
      );
      await soon(() => shown.contains('mine $i'));
    }
    await soon(() => history.sends.isEmpty);
    expect(wrong, isEmpty);
  });

  test('a message that failed can be sent again or deleted', () async {
    await connect();
    final history = await open();
    await server.stop();
    await session.state.until((state) => state.phase != .registered);
    for (final text in ['one', '/raw QUIT']) {
      session.send(
        CommandSend(id: Session.newId(), target: '#tea', text: text),
      );
    }
    await soon(
      () =>
          history.sends.length == 2 &&
          history.sends.every((send) => send.failure != null),
    );
    await history.forgetSend(history.sends.first);
    final failed = history.sends.single;
    await history.sendAgain(failed, mayBePlain: false);
    await soon(() => history.sends.singleOrNull?.failure != null);
    expect(history.sends.single.id, isNot(failed.id));
    expect((history.sends.single.command as CommandSend).text, '/raw QUIT');
  });

  test('a private message is sent again only as it was meant', () async {
    await connect();
    await session.keys.until((keys) => keys == .ready);
    void act(EncryptionAction action) =>
        session.send(CommandEncryption(nick: 'bob', action: action));
    act(const EncryptionActionStart());
    expect(await session.say('bob', 'secret'), isA<SendFailureWithheld>());
    final history = await open(null, 'bob');
    await soon(() => history.sends.isNotEmpty);
    await history.sendAgain(history.sends.single, mayBePlain: false);
    await soon(() => history.sends.singleOrNull?.failure != null);
    final failed = history.sends.single;
    expect(failed.isPrivate, isTrue);

    act(const EncryptionActionEnd());
    await history.sendAgain(failed, mayBePlain: false);
    // What left would be here by the time this answer is.
    await session.say('bob', 'words');
    final heard = server.clients.single.heard;
    expect(heard.where((line) => line.contains('PRIVMSG bob secret')), isEmpty);
    await soon(() => history.sends.singleOrNull?.id == failed.id);
    bool isOut() => heard.any((line) => line.contains('PRIVMSG bob secret'));
    await history.sendAgain(failed, mayBePlain: true);
    await soon(isOut);
  });

  test('a text for the lock we still see is never sent openly', () async {
    await connect();
    await session.keys.until((keys) => keys == .ready);
    void act(EncryptionAction action) =>
        session.send(CommandEncryption(nick: 'bob', action: action));
    act(const EncryptionActionStart());
    await session.untilEncryption<EncryptionStateNegotiating>('bob');
    act(const EncryptionActionEnd());
    session.send(
      CommandSend(
        id: Session.newId(),
        target: 'bob',
        text: 'secret',
        encryptedOnly: true,
      ),
    );
    final history = await open(null, 'bob');
    await soon(() => history.sends.singleOrNull?.failure != null);
    final failed = history.sends.single;
    expect(failed.isPrivate, isTrue);
    await history.sendAgain(failed, mayBePlain: false);
    // What left would be here by the time this answer is.
    await session.say('bob', 'the end');
    expect(
      server.clients.last.heard.where((line) => line.contains('secret')),
      isEmpty,
    );
  });

  test('nothing is sent again when the encryption ends just then', () async {
    await connect();
    await session.keys.until((keys) => keys == .ready);
    await server.clients.single.hangUp();
    await session.state.until((state) => state.phase != .registered);
    expect(await session.say('bob', 'words'), isA<SendFailureDisconnected>());
    await session.untilRegistered();
    void act(EncryptionAction action) =>
        session.send(CommandEncryption(nick: 'bob', action: action));
    act(const EncryptionActionStart());
    await session.untilEncryption<EncryptionStateNegotiating>('bob');
    expect(await session.say('bob', 'secret'), isA<SendFailureWithheld>());
    final history = await open(null, 'bob');
    await soon(
      () =>
          history.sends.length == 2 &&
          history.sends.every((send) => send.failure != null),
    );
    final sending = [
      for (final failed in history.sends)
        history.sendAgain(failed, mayBePlain: false),
    ];
    act(const EncryptionActionEnd());
    await sending.wait;
    // What left would be here by the time this answer is.
    await session.say('bob', 'the end');
    final heard = server.clients.last.heard;
    expect(heard.where((line) => line.contains('PRIVMSG bob')), hasLength(1));
    await soon(
      () => history.sends
          .map((send) => (send.command as CommandSend).text)
          .toSet()
          .containsAll({'words', 'secret'}),
    );
  });

  test(
    'nothing is sent again while the chat waits for its encryption',
    () async {
      await connect();
      await session.keys.until((keys) => keys == .ready);
      await server.clients.single.hangUp();
      await session.state.until((state) => state.phase != .registered);
      final history = await open(null, 'bob');
      expect(await session.say('bob', 'words'), isA<SendFailureDisconnected>());
      await soon(() => history.sends.singleOrNull?.failure != null);
      await session.untilRegistered();
      await phone.values.file.save();
      phone.fillDisk();
      addTearDown(phone.emptyDisk);
      session.send(
        const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
      );
      await session.encryptionRequests.until(
        (all) => all['bob']?.isRefused ?? false,
      );
      final failed = history.sends.single;
      await history.sendAgain(failed, mayBePlain: false);
      expect(history.sends.single.id, failed.id);
      await history.sendAgain(failed, mayBePlain: true);
      await soon(
        () => server.clients.last.heard.any(
          (it) => it.contains('PRIVMSG bob words'),
        ),
      );
    },
  );

  test('a message that failed goes to the new nick of the person', () async {
    await connect();
    await session.keys.until((keys) => keys == .ready);
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    expect(await session.say('bob', 'secret'), isA<SendFailureWithheld>());
    server.clients.single.say(':bob!u@h NICK rob');
    await session.untilEncryption<EncryptionStateNegotiating>('rob');
    final history = await open(null, 'rob');
    await soon(() => history.sends.isNotEmpty);
    session.send(
      const CommandEncryption(nick: 'rob', action: EncryptionActionEnd()),
    );
    await history.sendAgain(history.sends.single, mayBePlain: true);
    await soon(
      () => server.clients.single.heard.any(
        (line) => line.contains('PRIVMSG rob secret'),
      ),
    );
  });

  test('finds a message that only the server has', () async {
    await connect();
    tea.add(900);
    final history = await open();
    await history.loadOlder();
    expect(await history.locate('nowhere'), isNull);
    final place = await history.locate('m100');
    (await history.find(place))();
    expect(textsIn(history).single, contains('line 100'));
    expect(history.isAtEnd, isFalse);
    while (!history.isAtEnd) {
      expect(await history.loadNewer(), isTrue);
    }
    expect(textsIn(history).last.last, 'line 900');
  });

  test('changes a message in place', () async {
    await connect();
    tea.add(3);
    final history = await open();
    await history.loadOlder();
    server.clients.single.say(
      '@+reply=m2;+draft/react=👍 :carol!u@h TAGMSG #tea',
    );
    await soon(
      () => history.windows.single.messages.any(
        (saved) => saved.message.reactions.isNotEmpty,
      ),
    );
    expect(textsIn(history), [lines(1, 3)]);
  });
}
