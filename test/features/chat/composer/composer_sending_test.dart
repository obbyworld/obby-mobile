import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/composer/sent_texts.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

import '../../encryption/encryption_states.dart';
import 'composer_fixture.dart';

const _later = 'Sends when the chat is ready';

void main() {
  testWidgets('a slow tap sends as well', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    await it.keyboardSays('hello');
    await tester.longPress(it.sendButton);
    await tester.pump();
    expect(it.sent.single.text, 'hello');
  });

  testWidgets('sends a text as it is, for the engine to split', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    final text = '${'a long line ' * 100}\n\n  ```\n  code\n  ```';
    await it.keyboardSays(text);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.single.target, '#garden');
    expect(it.sent.single.text, text);
  });

  testWidgets('holds what goes to a chat that is not encrypted yet', (
    tester,
  ) async {
    final it = await ComposerFixture.start(tester);
    await it.show(chat: 'Iris');
    it.session.send(
      const CommandEncryption(nick: 'iris', action: EncryptionActionStart()),
    );
    Future<void> send(String text) async {
      await it.focus();
      await it.keyboardSays(text);
      await tester.tap(it.sendButton);
      await tester.pump();
    }

    await send('secret');
    expect(it.text, 'secret');
    expect(find.textContaining('encryption has not started'), findsOne);
    await it.show();
    for (final line in [
      '/msg IRIS secret',
      '/msg iris!u@h secret',
      '/msg tom,@iris secret',
      '/notice iris secret',
    ]) {
      await send(line);
      expect(it.text, line);
      expect(it.commands.whereType<CommandSendRawLine>(), isEmpty);
    }
    expect(it.sent, isEmpty);
    await send('/msg IRIS secret');

    it.session.giveUpEncrypting('iris');
    await tester.tap(it.sendButton);
    while (it.sent.isEmpty) {
      await it.hearFromEngine();
    }
    expect(it.sent.single.target, 'IRIS');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('asks to encrypt what goes to a chat that shows a lock', (
    tester,
  ) async {
    final it = await ComposerFixture.start(tester);
    Future<List<bool?>> sendsTo(EncryptionState encryption) async {
      await it.know(
        targets: [
          targetOf('#garden'),
          targetOf('Iris', memberCount: 0, encryption: encryption),
        ],
      );
      final before = it.sent.length;
      for (final (chat, text) in [
        ('Iris', 'hello'),
        ('Iris', '/me waves'),
        ('#garden', '/msg iris hello'),
        ('#garden', '/msg tom,iris hello'),
        ('#garden', '/privmsg iris :hello'),
        ('#garden', '/whisper iris hello'),
        ('#garden', 'hello'),
        ('#garden', '/msg tom hello'),
      ]) {
        await it.show(chat: chat);
        await it.focus();
        await it.keyboardSays(text);
        await tester.tap(it.sendButton);
        await tester.pump();
        while (it.session.encryptionRequests.value.isNotEmpty) {
          await it.hearFromEngine();
        }
      }
      return [for (final sent in it.sent.skip(before)) sent.encryptedOnly];
    }

    for (final MapEntry(key: name, value: state) in encryptionStates.entries) {
      final isOpen = const {'none', 'offered'}.contains(name);
      final toIris = isOpen ? null : true;
      // The first text waits until the lock closes, and a command does not.
      final waits = const {'negotiating', 'closed', 'stopped'}.contains(name);
      expect(await sendsTo(state), [
        ...List.filled(waits ? 5 : 6, toIris),
        null,
        null,
      ], reason: name);
    }
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('sends nothing for spaces and lines', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    await it.keyboardSays('  \n ');
    await tester.tap(it.sendButton);
    await tester.sendKeyEvent(.enter);
    expect(it.sent, isEmpty);
  });

  testWidgets('never sends a command as a message', (tester) async {
    final it = await ComposerFixture.start(tester);
    await it.show();
    await it.focus();
    for (final text in ['/', '/ oper ada secret']) {
      await it.keyboardSays(text);
      await tester.tap(it.sendButton);
      expect(it.text, text);
    }
    expect(it.commands, isEmpty);
    for (final (typed, sent) in [
      ('//etc/hosts', '/etc/hosts'),
      ('///x', '//x'),
      (' //raw QUIT', ' /raw QUIT'),
    ]) {
      await it.keyboardSays(typed);
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.sent.last.text, sent);
      expect(SentTexts.of(it.session, '#garden').first, typed);
    }
    expect(it.commands.whereType<CommandSendRawLine>(), isEmpty);
  });

  testWidgets('sends a reply as a message where tags are missing', (
    tester,
  ) async {
    final it = await ComposerFixture.start(tester);
    await it.know(canReply: false);
    await it.show();
    it.answering.value = messageOf('bob', 'hi');
    await tester.pump();
    await it.keyboardSays('hello');
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.single.replyTo, isNull);
  });

  group('a chat that takes no messages', () {
    testWidgets('says that we are not connected and keeps the text', (
      tester,
    ) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.know(phase: .disconnected, targets: []);
      expect(find.text('Not connected'), findsOne);
      await it.focus();
      await it.keyboardSays('hello');
      expect(find.text('Not connected').hitTestable(), findsNothing);
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.commands, isEmpty);
      expect(it.text, 'hello');
      expect(find.text(_later), findsOne);
    });

    testWidgets('gets the text once it takes messages', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await it.know(phase: .disconnected, targets: []);
      await tester.tap(it.sendButton);
      await tester.pump();
      await it.know(targets: []);
      expect(it.sent, isEmpty);
      await it.know();
      expect(it.sent.single.text, 'hello');
      expect(it.text, isEmpty);
      expect(find.text(_later), findsNothing);

      await it.know(phase: .disconnected, targets: []);
      await it.know();
      expect(it.sent, hasLength(1));
    });

    for (final (what, change)
        in <(String, Future<void> Function(ComposerFixture))>[
          (
            'typed since',
            (it) async {
              await it.keyboardSays('hello!');
              await it.keyboardSays('hello');
            },
          ),
          (
            'left the chat since',
            (it) async {
              await it.leave();
              await it.show();
            },
          ),
          (
            'answers something since',
            (it) async => it.answering.value = messageOf('bob', 'hi'),
          ),
          (
            'got more to send since',
            (it) async => it.drafts.add(
              server,
              '#garden',
              const Draft(text: 'more'),
              isKept: true,
            ),
          ),
        ]) {
      testWidgets('gets nothing from a reader who $what', (tester) async {
        final it = await ComposerFixture.start(tester);
        await it.show();
        await it.focus();
        await it.keyboardSays('hello');
        await it.know(phase: .disconnected, targets: []);
        await tester.tap(it.sendButton);
        await tester.pump();
        await change(it);
        await tester.pump();
        expect(find.text(_later), findsNothing);
        await it.know();
        expect(it.sent, isEmpty);
        expect(it.text, startsWith('hello'));
      });
    }

    testWidgets('gets nothing after a minute', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await it.know(phase: .disconnected, targets: []);
      await tester.tap(it.sendButton);
      await tester.pump(const Duration(seconds: 59));
      expect(find.text(_later), findsOne);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(_later), findsNothing);
      expect(find.text('Not connected').hitTestable(), findsOne);
      await it.know();
      expect(it.sent, isEmpty);
      expect(it.text, 'hello');
      await tester.tap(it.sendButton);
      expect(it.sent.single.text, 'hello');
    });

    group('and is encrypted', () {
      const lost = EncryptionStateStopped(reason: .sessionLost);

      Future<ComposerFixture> hold(
        WidgetTester tester,
        EncryptionState encryption,
      ) async {
        final it = await ComposerFixture.start(tester);
        await it.show(chat: 'bob');
        await it.focus();
        await it.keyboardSays('secret');
        await it.know(
          phase: .disconnected,
          targets: [targetOf('bob', encryption: encryption)],
        );
        await tester.tap(it.sendButton);
        await tester.pump();
        expect(find.text(_later), findsOne);
        return it;
      }

      Future<void> become(ComposerFixture it, EncryptionState encryption) =>
          it.know(targets: [targetOf('bob', encryption: encryption)]);

      testWidgets('gets the text once that has begun again', (tester) async {
        final it = await hold(tester, lost);
        List<CommandEncryption> asked() =>
            it.commands.whereType<CommandEncryption>().toList();
        expect(asked(), isEmpty);
        for (final state in const [
          lost,
          EncryptionStateNegotiating(),
          EncryptionStateEstablished(verified: false, peerClosed: true),
          lost,
        ]) {
          await become(it, state);
          expect(it.sent, isEmpty);
          expect(find.text(_later), findsOne);
          while (asked().isEmpty) {
            await it.hearFromEngine();
          }
          expect(asked().single.nick, 'bob');
          expect(asked().single.action, isA<EncryptionActionStart>());
        }
        await become(
          it,
          const EncryptionStateEstablished(verified: false, peerClosed: false),
        );
        expect(it.sent.single.text, 'secret');
        expect(it.text, isEmpty);
      });

      Future<ComposerFixture> sendTo(
        WidgetTester tester,
        EncryptionState encryption,
      ) async {
        final it = await ComposerFixture.start(tester);
        await it.show(chat: 'bob');
        await become(it, encryption);
        await it.focus();
        await it.keyboardSays('secret');
        await tester.tap(it.sendButton);
        await tester.pump();
        return it;
      }

      Future<void> untilAsked(ComposerFixture it) async {
        while (it.session.encryptionRequests.value.isNotEmpty) {
          await it.hearFromEngine();
        }
      }

      for (final (name, state) in const [
        ('lost', lost),
        ('unanswered', EncryptionStateStopped(reason: .noResponse)),
        ('on its way', EncryptionStateNegotiating()),
        (
          'closed by them',
          EncryptionStateEstablished(verified: false, peerClosed: true),
        ),
      ]) {
        testWidgets('waits with a text while the lock is $name', (
          tester,
        ) async {
          final it = await sendTo(tester, state);
          expect(it.sent, isEmpty);
          expect(find.text(_later), findsOne);
          await tester.tap(it.sendButton);
          await tester.pump();
          expect(find.text(_later), findsOne);
          await untilAsked(it);
          await become(it, const EncryptionStateNegotiating());
          await become(
            it,
            const EncryptionStateEstablished(
              verified: false,
              peerClosed: false,
            ),
          );
          expect(it.sent.single.text, 'secret');
          expect(it.sent.single.encryptedOnly, isTrue);
          expect(it.text, isEmpty);
        });
      }

      for (final (state, reason) in const [
        (
          EncryptionStateStopped(reason: .rejected),
          'this chat is not encrypted yet',
        ),
        (EncryptionStateKeyChanged(previousSafetyNumber: oldNumber), 'key'),
      ]) {
        testWidgets('waits for the reader when it is $state', (tester) async {
          final direct = await sendTo(tester, state);
          expect(direct.sent.single.text, 'secret');
          expect(direct.commands.whereType<CommandEncryption>(), isEmpty);
          await direct.focus();
          await direct.keyboardSays('secret');
          await become(direct, lost);
          await tester.tap(direct.sendButton);
          await tester.pump();
          expect(find.text(_later), findsOne);
          await untilAsked(direct);
          await become(direct, state);
          await tester.pump();
          expect(find.text(_later), findsNothing);
          expect(find.textContaining(reason), findsOne);
          expect(direct.sent, hasLength(1));
          expect(direct.text, 'secret');
        });
      }

      testWidgets('waits with a file and an answer until the lock closes', (
        tester,
      ) async {
        final it = await ComposerFixture.start(tester);
        Future<void> lockIs(EncryptionState encryption) => it.know(
          fileHosts: const ['https://files.example.test/put'],
          targets: [targetOf('bob', encryption: encryption)],
        );
        await lockIs(lost);
        await it.show(chat: 'bob');
        it.answering.value = messageOf('bob', 'where?');
        await tester.pump();
        await it.attach({'a.txt': 'secret'.codeUnits}, to: 'bob');
        await tester.tap(it.sendButton);
        await tester.pump();
        expect(find.text(_later), findsOne);
        expect(it.session.outbox.to('bob'), isEmpty);
        await untilAsked(it);
        await lockIs(
          const EncryptionStateKeyChanged(previousSafetyNumber: oldNumber),
        );
        await tester.pump();
        expect(find.textContaining('the encryption key changed'), findsOne);
        expect(it.session.outbox.to('bob'), isEmpty);
        expect(it.drafts.read(server, 'bob').attachments, hasLength(1));
        await lockIs(
          const EncryptionStateEstablished(verified: false, peerClosed: false),
        );
        expect(it.session.outbox.to('bob'), hasLength(1));
        expect(it.session.outbox.problemIn('bob'), isNull);
        expect(it.answering.value, isNull);
        await it.leave();
      });

      testWidgets('gets a file from the open chat only after another tap', (
        tester,
      ) async {
        final it = await ComposerFixture.start(tester);
        const hosts = ['https://files.example.test/put'];
        await it.know(fileHosts: hosts, targets: [targetOf('bob')]);
        await it.show(chat: 'bob');
        await it.attach({'a.txt': 'secret'.codeUnits}, to: 'bob');
        await it.know(
          phase: .disconnected,
          fileHosts: hosts,
          targets: [targetOf('bob')],
        );
        await tester.tap(it.sendButton);
        await tester.pump();
        expect(find.text(_later), findsOne);
        for (final phase in [
          ConnectionPhase.disconnected,
          ConnectionPhase.registered,
        ]) {
          await it.know(
            phase: phase,
            fileHosts: hosts,
            targets: [
              targetOf(
                'bob',
                encryption: const EncryptionStateEstablished(
                  verified: false,
                  peerClosed: false,
                ),
              ),
            ],
          );
        }
        expect(it.session.outbox.to('bob'), isEmpty);
        expect(it.session.outbox.problemIn('bob'), isNull);
        expect(find.text(_later), findsNothing);
        expect(it.drafts.read(server, 'bob').attachments, hasLength(1));
        await tester.tap(it.sendButton);
        expect(it.session.outbox.to('bob'), hasLength(1));
        await it.leave();
      });

      testWidgets('says why the text is still here after a minute', (
        tester,
      ) async {
        final it = await hold(tester, lost);
        await become(it, lost);
        final colors = ObbyColors.of(tester.element(find.text(_later)));
        Color? colorOf(Finder line) => tester.widget<Text>(line).style!.color;
        expect(colorOf(find.text(_later)), colors.muted);
        await tester.pump(const Duration(minutes: 1));
        final failed = find.textContaining('this chat is not encrypted yet');
        expect(colorOf(failed), colors.danger);
        await become(
          it,
          const EncryptionStateEstablished(verified: false, peerClosed: false),
        );
        expect(it.sent, isEmpty);
        expect(it.text, 'secret');
      });

      testWidgets('gets nothing in the open once that has ended', (
        tester,
      ) async {
        final it = await hold(tester, lost);
        await it.know(phase: .disconnected, targets: [targetOf('bob')]);
        await become(it, const EncryptionStateNone());
        expect(it.sent, isEmpty);
        expect(it.text, 'secret');
        expect(find.text(_later), findsNothing);
      });

      testWidgets('gets a text for an open chat when they only offer that', (
        tester,
      ) async {
        final it = await hold(tester, const EncryptionStateNone());
        await become(it, const EncryptionStateOfferReceived());
        expect(it.sent.single.text, 'secret');
        expect(it.sent.single.encryptedOnly, isNull);
        expect(it.text, isEmpty);
      });

      testWidgets('gets nothing in the open from who gave that up', (
        tester,
      ) async {
        final it = await hold(tester, const EncryptionStateNone());
        it.session
          ..send(
            const CommandEncryption(
              nick: 'bob',
              action: EncryptionActionStart(),
            ),
          )
          ..giveUpEncrypting('bob');
        await become(it, const EncryptionStateNone());
        expect(it.sent, isEmpty);
        expect(it.text, 'secret');
        expect(find.text(_later), findsNothing);
      });
    });

    for (final (chat, text) in [
      ('#garden', '/me waves'),
      ('#garden', '/msg bob hi'),
      ('#garden', 'identify hunter2'),
      ('NickServ', 'help'),
    ]) {
      testWidgets('never gets "$text" later', (tester) async {
        final it = await ComposerFixture.start(tester);
        await it.show(chat: chat);
        await it.focus();
        await it.keyboardSays(text);
        await it.know(phase: .disconnected, targets: []);
        await tester.tap(it.sendButton);
        await tester.pump();
        expect(find.text('Not connected').hitTestable(), findsOne);
        await it.know();
        expect(it.sent, isEmpty);
        expect(it.text, text);
      });
    }

    testWidgets('says that we are not in the channel', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      expect(find.text('Message #garden'), findsOne);
      await it.know(targets: [], isCaughtUp: false);
      expect(find.text('Not connected'), findsOne);
      await it.know(targets: []);
      expect(find.text('You are no longer in this channel'), findsOne);
      await it.know(targets: [targetOf('#Garden', memberCount: 0)]);
      expect(find.text('You are no longer in this channel'), findsOne);
      await it.know(targets: [targetOf('#Garden')]);
      expect(find.text('Message #garden'), findsOne);
    });

    testWidgets('is never a person', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.know(targets: []);
      await it.show(chat: 'bob');
      expect(find.text('Message bob'), findsOne);
    });
  });

  group('typing', () {
    testWidgets('is told every three seconds at most', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      for (var i = 1; i <= 7; i++) {
        await it.keyboardSays('a' * i);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(it.typing, ['active', 'active', 'active']);
      await tester.pump(const Duration(seconds: 10));
      expect(it.typing, hasLength(3));
    });

    testWidgets('ends when the text is gone, after the pause', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('a');
      await it.keyboardSays('');
      expect(it.typing, ['active']);
      await tester.pump(const Duration(seconds: 3));
      expect(it.typing, ['active', 'done']);
      await tester.pump(const Duration(seconds: 3));
      await it.keyboardSays('b');
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(it.typing, ['active', 'done', 'active', 'done']);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('goes on when we write again within the pause', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('a');
      await tester.tap(it.sendButton);
      await tester.pump();
      await it.keyboardSays('b');
      await tester.pump(const Duration(seconds: 4));
      expect(it.typing, ['active']);
    });

    testWidgets('is not told for a command', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('/');
      await it.keyboardSays('/join');
      expect(it.typing, isEmpty);
    });

    testWidgets('is not told when the reader does not want it', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.set(Setting.sendTyping, false);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      expect(it.typing, isEmpty);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('is not told for a draft that we only open', (tester) async {
      final it = await ComposerFixture.start(tester);
      await it.show();
      await it.focus();
      await it.keyboardSays('hello');
      await it.show(chat: 'bob');
      await it.show();
      await tester.pump(const Duration(seconds: 4));
      expect(it.text, 'hello');
      expect(it.typing, ['active']);
    });
  });
}
