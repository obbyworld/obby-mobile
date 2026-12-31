import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/channel_list_pane.dart';
import 'package:obby_mobile/features/chat/waiting_row.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/features/encryption/encryption_sheet.dart';
import 'package:record_platform_interface/record_platform_interface.dart';

import '../../tool/demo/fake_file_picker.dart';
import '../../tool/demo/fake_recorder.dart';
import '../engine/engine_fixture.dart';
import '../engine/relay_server.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  late Phone other;
  late AppFolders folders;

  /// Opens our chat with iris, who sits at another device.
  Future<(ScriptedServer, Session)> open(
    WidgetTester tester, {
    bool hasLostKeys = false,
    bool Function(String line)? loses,
  }) async {
    final server = await startRelay(loses: loses);
    other = await Phone.start()
      ..addServer('other', port: server.port, nick: 'iris');
    await tester.open(
      folders = await phoneOn(
        server.port,
        change: (values) {
          values.of(Setting.openChat, server: 'one').value = 'iris';
          if (hasLostKeys) {
            values.of(Setting.keysMark, server: 'one').value = 'changing';
          }
        },
      ),
    );
    await tester.until(() => find.byType(EncryptionLock).evaluate().isNotEmpty);
    final iris = (await other.connect())['other']!;
    await tester.draw(iris.untilRegistered());
    return (server, iris);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.draw(other.disconnect());
    await tester.leave();
  }

  bool wasPlain(ScriptedServer server, String text) => server.clients
      .expand((client) => client.heard)
      .any((line) => line.contains(text));

  Finder lock(String name) => find.descendant(
    of: find.byType(EncryptionLock),
    matching: find.byTooltip(name),
  );

  Future<void> untilLock(WidgetTester tester, String name) =>
      tester.until(() => lock(name).evaluate().isNotEmpty);

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Send message'));
  }

  Future<void> beTall(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 40));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Tries a message again while there is no connection.
  Future<ScriptedServer> failOffline(
    WidgetTester tester,
    ScriptedServer server,
  ) async {
    await server.stop();
    await tester.untilShown('Not connected');
    await tester.tapText('Try again');
    await tester.untilShown('Not sent, because there was no connection');
    final next = await startRelay(port: server.port);
    await tester.until(() => find.text('Not connected').evaluate().isEmpty);
    return next;
  }

  Future<void> end(WidgetTester tester, String action) async {
    await tester.tapText(action);
    await tester.untilShown('End encryption?');
    await tester.tapText('End encryption');
    await untilLock(tester, 'Not encrypted');
  }

  /// One tap must not send a private message as plain text unless its button
  /// says so.
  Future<void> expectPlainOnlyWhenTold(
    WidgetTester tester,
    ScriptedServer server,
  ) async {
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Try again'), findsNothing);
    expect(wasPlain(server, 'secret'), isFalse);
    await tester.tapText('Send unencrypted');
    await tester.until(() => wasPlain(server, 'secret'));
    await leave(tester);
  }

  testWidgets('we encrypt a chat from its lock and end it there', (
    tester,
  ) async {
    final (server, iris) = await open(tester);
    await untilLock(tester, 'Not encrypted');
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await tester.untilShown('Encrypting with \u2068iris\u2069…');
    final offer = await tester.draw(
      iris.untilEncryption<EncryptionStateOfferReceived>('maya'),
    );
    iris.send(
      CommandEncryption(
        nick: 'maya',
        action: EncryptionActionAccept(safetyNumber: offer.safetyNumber!),
      ),
    );
    await untilLock(tester, 'Encrypted, not verified');
    await closeSheet(tester);
    await say(tester, 'only for iris');
    await tester.draw(
      iris.untilSaved('maya', (texts) => texts.contains('only for iris')),
    );
    expect(wasPlain(server, 'only for iris'), isFalse);

    await tester.tap(lock('Encrypted, not verified'));
    await tester.tapText('End encryption');
    await tester.untilShown('End encryption?');
    await tester.tapText('End encryption');
    await untilLock(tester, 'Not encrypted');
    await leave(tester);
  });

  testWidgets('a chat closed on its way to be encrypted stays with us', (
    tester,
  ) async {
    final (_, iris) = await open(tester);
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    final MapEntry(key: session, value: news) = startup.news.entries.single;
    final forgotten = <ModelChange>[];
    session.events.expand((events) => events).listen((event) {
      if (event case ObbyEventModelChanged(
        :final ModelChangeConversationForgotten change,
      )) {
        forgotten.add(change);
      }
    });
    bool isWithUs() => session.targets.value.any((it) => !it.isChannel);
    TargetSummary chat() =>
        session.targets.value.singleWhere((it) => !it.isChannel);
    Future<void> closeAndEnd() async {
      expect(chat().encryption, isA<EncryptionStateNone>());
      news.closeChat(chat());
      await tester.until(() => chat().encryption is! EncryptionStateNone);
      session.send(
        const CommandEncryption(nick: 'iris', action: EncryptionActionEnd()),
      );
      await tester.until(() => chat().encryption is EncryptionStateNone);
      await tester.pump(const Duration(seconds: 1));
      expect(forgotten, isEmpty);
      expect(news.closed.value, isEmpty);
    }

    expect(await tester.draw(iris.say('maya', 'hello')), isNull);
    await tester.until(isWithUs);
    session.send(
      const CommandEncryption(nick: 'iris', action: EncryptionActionStart()),
    );
    await closeAndEnd();

    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    // Without a frame the app does not hear of it.
    while ((await session.readTarget('iris'))!.encryption
        is EncryptionStateNone) {}
    await closeAndEnd();

    news.closeChat(chat());
    await tester.until(() => !isWithUs());
    expect(forgotten, hasLength(1));
    await leave(tester);
  });

  testWidgets('we accept the encryption another person offers', (tester) async {
    final (server, iris) = await open(tester);
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    await tester.untilShown(
      '\u2068iris\u2069 wants to start an encrypted chat\n'
      'Messages are not encrypted until you accept',
    );
    await tester.enterText(find.byType(TextField), 'Yes');
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 568)
      ..viewInsets = const FakeViewPadding(bottom: 340);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await tester.tapText('Accept');
    await untilLock(tester, 'Encrypted, not verified');
    expect(await tester.draw(iris.say('maya', 'only for maya')), isNull);
    await tester.until(
      () => find
          .textContaining('only for maya', findRichText: true)
          .evaluate()
          .isNotEmpty,
    );
    expect(wasPlain(server, 'only for maya'), isFalse);
    await leave(tester);
  });

  for (final (what, isRestarted) in [
    ('the app starts again', true),
    ('the connection comes back', false),
  ]) {
    testWidgets('a held text goes out encrypted when $what', (tester) async {
      var isOut = false;
      final (server, iris) = await open(
        tester,
        loses: (line) => isOut && line.startsWith('CAP LS'),
      );
      iris.send(
        const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
      );
      await tester.tapText('Accept');
      await untilLock(tester, 'Encrypted, not verified');
      Future<Object?> hangUp() =>
          server.clients.lastWhere((it) => it.nick == 'maya').hangUp();
      isOut = true;
      if (isRestarted) {
        await tester.leave();
        await tester.open(folders);
      } else {
        await hangUp();
      }
      await tester.untilShown('Not connected');
      await say(tester, 'only for iris');
      await tester.untilShown('Sends when the chat is ready');
      isOut = false;
      await hangUp();
      await tester.draw(
        iris.untilSaved('maya', (texts) => texts.contains('only for iris')),
      );
      expect(wasPlain(server, 'only for iris'), isFalse);
      expect(find.text('Try again'), findsNothing);
      await leave(tester);
    });
  }

  testWidgets('the first text after a restart waits until the lock closes', (
    tester,
  ) async {
    final (server, iris) = await open(tester);
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    await tester.tapText('Accept');
    await untilLock(tester, 'Encrypted, not verified');
    Future<void> restart() async {
      await tester.leave();
      await tester.open(folders);
      await untilLock(tester, 'Encryption stopped');
    }

    await restart();
    await say(tester, 'only for iris');
    await tester.draw(
      iris.untilSaved('maya', (texts) => texts.contains('only for iris')),
    );
    await untilLock(tester, 'Encrypted, not verified');
    expect(find.text('Try again'), findsNothing);

    await tester.draw(other.disconnect());
    await restart();
    await say(tester, 'still a secret');
    await tester.untilShown('Sends when the chat is ready');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sends when the chat is ready'), findsOne);
    expect(find.widgetWithText(TextField, 'still a secret'), findsOne);
    expect(find.byType(WaitingRow), findsNothing);
    expect(wasPlain(server, 'only for iris'), isFalse);
    expect(wasPlain(server, 'still a secret'), isFalse);
    await tester.leave();
  });

  group('a file', () {
    late List<List<int>> uploaded;
    late HttpServer host;
    late FakeRecorder microphone;

    setUp(() async {
      microphone = RecordPlatform.instance = FakeRecorder();
      uploaded = [];
      host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((request) async {
          uploaded.add([await for (final part in request) ...part]);
          request.response
            ..statusCode = HttpStatus.created
            ..headers.set('location', '/${uploaded.length}');
          await request.response.close();
        });
    });
    tearDown(() => host.close(force: true));

    void offerHost(ScriptedServer server) {
      for (final client in server.clients) {
        client.say(
          ':irc.test 005 ${client.nick} '
          'draft/FILEHOST=http://127.0.0.1:${host.port} :are supported',
        );
      }
    }

    Future<(ScriptedServer, Session)> encrypt(WidgetTester tester) async {
      final (server, iris) = await open(tester);
      iris.send(
        const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
      );
      await tester.tapText('Accept');
      await untilLock(tester, 'Encrypted, not verified');
      offerHost(server);
      return (server, iris);
    }

    Future<void> restart(
      WidgetTester tester,
      ScriptedServer server, {
      Stream<Shared> shared = const Stream.empty(),
    }) async {
      await tester.leave();
      await tester.open(folders, shared: shared);
      await untilLock(tester, 'Encryption stopped');
      offerHost(server);
    }

    Future<void> tapShown(WidgetTester tester, String name) async {
      await tester.until(() => find.byTooltip(name).evaluate().isNotEmpty);
      await tester.tap(find.byTooltip(name));
    }

    Future<void> record(WidgetTester tester) async {
      await tapShown(tester, 'Record voice message');
      await tester.until(() => microphone.isOn);
      microphone.hear();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Stop recording'));
      await tester.untilShown('Voice message');
    }

    File newFile(String text) {
      final folder = Directory.systemTemp.createTempSync('phone');
      addTearDown(() => folder.deleteSync(recursive: true));
      return File('${folder.path}/notes.txt')..writeAsStringSync(text);
    }

    Future<void> attach(WidgetTester tester, String text) async {
      FilePickerPlatform.instance = FakeFilePicker()
        ..chosen = [newFile(text).path];
      await tapShown(tester, 'Attach');
      await tester.tapText('Choose file');
      await tester.untilShown('notes.txt');
    }

    /// The names of the first [count] files that iris got.
    Future<List<String>> received(
      WidgetTester tester,
      Session iris,
      int count,
    ) async {
      final names = <String>[];
      await tester.draw(
        soon(() {
          unawaited(
            iris
                .timelineOf('maya')
                .newest()
                .then(
                  (page) => names
                    ..clear()
                    ..addAll([
                      for (final row in page.messages)
                        if (row.message.encryption case MessageEncryptionFile(
                          :final file,
                        ))
                          file.name,
                    ]),
                ),
          );
          return names.length == count;
        }),
      );
      return names;
    }

    void expectOnlyEncrypted(String content) => expect(
      uploaded.map(String.fromCharCodes),
      isNot(contains(contains(content))),
    );

    testWidgets('goes out encrypted when we record it', (tester) async {
      final (_, iris) = await encrypt(tester);
      await record(tester);
      expect(uploaded, isEmpty);
      await tester.tap(find.byTooltip('Send message'));
      expect(await received(tester, iris, 1), [
        matches(r'^voice-message-.*\.aac$'),
      ]);
      expect(uploaded, hasLength(1));
      expectOnlyEncrypted(String.fromCharCodes(FakeRecorder.frame));
      await leave(tester);
    });

    testWidgets('waits after a restart until the lock closes', (tester) async {
      final (server, iris) = await encrypt(tester);
      await restart(tester, server);
      await attach(tester, 'only for iris');
      expect(uploaded, isEmpty);
      await tester.tap(find.byTooltip('Send message'));
      expect(await received(tester, iris, 1), ['notes.txt']);
      await untilLock(tester, 'Encrypted, not verified');

      await restart(tester, server);
      await record(tester);
      expect(uploaded, hasLength(1));
      await tester.tap(find.byTooltip('Send message'));
      expect(await received(tester, iris, 2), [
        'notes.txt',
        startsWith('voice-message-'),
      ]);

      await tester.draw(other.disconnect());
      final SharedFiles files = (
        files: [(file: newFile('still a secret'), name: null)],
        missing: null,
      );
      await restart(
        tester,
        server,
        shared: Stream.value((text: '', files: SynchronousFuture(files))),
      );
      final chat = find.widgetWithText(ListTile, 'iris');
      await tester.until(
        () =>
            chat.evaluate().isNotEmpty && tester.widget<ListTile>(chat).enabled,
      );
      await tester.tap(chat);
      await tester.untilShown('notes.txt');
      await tester.tap(find.byTooltip('Send message'));
      await tester.untilShown('Sends when the chat is ready');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Sends when the chat is ready'), findsOne);
      expect(find.text('notes.txt'), findsOne);
      expect(uploaded, hasLength(2));
      expectOnlyEncrypted('only for iris');
      expectOnlyEncrypted(String.fromCharCodes(FakeRecorder.frame));
      await tester.leave();
    });
  });

  testWidgets('what encryption held back goes out plain only when we say so', (
    tester,
  ) async {
    await beTall(tester);
    final (server, iris) = await open(tester);
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await tester.draw(
      iris.untilEncryption<EncryptionStateOfferReceived>('maya'),
    );
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionReject()),
    );
    await tester.untilShown('\u2068iris\u2069 declined encryption');
    await closeSheet(tester);

    final texts = [
      'secret one',
      '/me has a secret two',
      '/msg iris secret three',
      '/msg IRIS secret four',
    ];
    for (final text in texts) {
      await say(tester, text);
      await tester.until(
        () =>
            find.text('Try again').evaluate().length == texts.indexOf(text) + 1,
      );
      await tester.enterText(find.byType(TextField), '');
    }
    for (final line in ['PRIVMSG iris', 'NOTICE iris', 'PRIVMSG x,iris']) {
      await say(tester, '/raw $line :secret five');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField), '');
    }
    await tester.tap(find.text('Try again').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.until(
      () => find.text('Try again').evaluate().length == texts.length,
    );
    expect(find.text('Send unencrypted'), findsNothing);
    expect(wasPlain(server, 'secret'), isFalse);

    await tester.tapText('Cancel encryption');
    await tester.untilShown('End encryption?');
    await tester.tapText('End encryption');
    await untilLock(tester, 'Not encrypted');
    await tester.pump(const Duration(seconds: 1));
    await tester.until(
      () => find.text('Send unencrypted').evaluate().length == texts.length,
    );
    expect(find.text('Try again'), findsNothing);
    expect(wasPlain(server, 'secret'), isFalse);

    await tester.tap(find.text('Send unencrypted').first);
    await tester.until(() => wasPlain(server, 'secret'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.until(
      () => find.text('Send unencrypted').evaluate().length == texts.length - 1,
    );
    await leave(tester);
  });

  testWidgets('a message held back without our keys stays private once we have '
      'new ones', (tester) async {
    await beTall(tester);
    var (server, _) = await open(tester, hasLostKeys: true);
    await tester.untilShown('Make new keys');
    await say(tester, 'my secret');
    await tester.untilShown('Try again');
    server = await failOffline(tester, server);
    await tester.tapText('Make new keys');
    await tester.untilShown('Make new encryption keys?');
    await tester.tapText('Make new keys');
    await untilLock(tester, 'Not encrypted');
    await expectPlainOnlyWhenTold(tester, server);
  });

  testWidgets('a message stays private after an offer that nobody answered', (
    tester,
  ) async {
    await beTall(tester);
    var (server, _) = await open(tester);
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await closeSheet(tester);
    await say(tester, '/me has a secret');
    await tester.untilShown('Try again');
    server = await failOffline(tester, server);
    await end(tester, 'Cancel encryption');
    expect(
      tester.widget<WaitingRow>(find.byType(WaitingRow)).message.encryption,
      isNotNull,
      reason: 'a link in it must stay a link',
    );
    await expectPlainOnlyWhenTold(tester, server);
  });

  testWidgets('a message that was lost on its way stays private', (
    tester,
  ) async {
    await beTall(tester);
    var losesAll = false;
    var (server, iris) = await open(tester, loses: (_) => losesAll);
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    await tester.tapText('Accept');
    await untilLock(tester, 'Encrypted, not verified');
    losesAll = true;
    await say(tester, 'my secret');
    await tester.pump(const Duration(milliseconds: 500));
    await server.stop();
    await tester.untilShown('Try again');
    server = await startRelay(port: server.port);
    await tester.until(() => find.text('Not connected').evaluate().isEmpty);
    await untilLock(tester, 'Encrypted, not verified');
    await tester.tap(lock('Encrypted, not verified'));
    await end(tester, 'End encryption');
    await tester.until(() => find.byType(EncryptionDetails).evaluate().isEmpty);
    await expectPlainOnlyWhenTold(tester, server);
  });

  testWidgets('no text leaves unencrypted because the disk is full', (
    tester,
  ) async {
    await beTall(tester);
    final (server, _) = await open(tester);
    final blocker = Directory('${folders.values.path}.new')..createSync();
    const refused =
        'Not encrypted: this device could not save your keys. '
        'Free some space and try again';
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await tester.until(() => find.text(refused).evaluate().length == 2);
    await closeSheet(tester);
    await say(tester, 'my secret');
    await tester.untilShown(
      'Message not sent: encryption has not started yet. Try again, or close '
      'the note above the chat to send unencrypted.',
    );
    await tester.tapText('Try again');
    await tester.untilShown(refused);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(wasPlain(server, 'secret'), isFalse);

    blocker.deleteSync();
    await tester.tapText('Try again');
    await tester.untilShown('Encrypting with \u2068iris\u2069…');
    expect(find.text(refused), findsNothing);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(wasPlain(server, 'secret'), isFalse);
    await leave(tester);
  });

  testWidgets('a chat closes after the disk refused to encrypt it', (
    tester,
  ) async {
    final (_, iris) = await open(tester);
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    final MapEntry(key: session, value: news) = startup.news.entries.single;
    TargetSummary? chat() => session.targets.value
        .where((target) => target.name == 'iris')
        .firstOrNull;
    expect(await tester.draw(iris.say('maya', 'hello')), isNull);
    await tester.until(() => chat() != null);
    final blocker = Directory('${folders.values.path}.new')..createSync();
    session.send(
      const CommandEncryption(nick: 'iris', action: EncryptionActionStart()),
    );
    await tester.until(
      () => session.encryptionRequests.value['iris']?.isRefused ?? false,
    );
    blocker.deleteSync();
    news.closeChat(chat()!);
    await tester.until(() => chat() == null);
    expect(session.encryptionRequests.value, isEmpty);
    await leave(tester);
  });

  testWidgets('the lock stays beside the text while the header has no room', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.binding.setSurfaceSize(const Size(700, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(700, 360)
      ..viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ChatHeader), findsNothing);
    final (lockAt, fieldAt) = (
      tester.getRect(lock('Not encrypted')),
      tester.getRect(find.byType(TextField)),
    );
    expect(lockAt.right, lessThanOrEqualTo(fieldAt.left));
    expect(lockAt.overlaps(fieldAt.inflate(48)), isTrue);
    await tester.tap(lock('Not encrypted'));
    await tester.untilShown('Encrypt this chat');
    await leave(tester);
  });

  testWidgets('what we decide about one nick never reaches the next', (
    tester,
  ) async {
    await beTall(tester);
    final (server, _) = await open(tester);
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await tester.tapText('Cancel encryption');
    await tester.untilShown('End encryption?');
    server.clients
        .lastWhere((client) => client.nick == 'maya')
        .say(':iris!u@h NICK lily');
    await tester.until(() => find.text('End encryption?').evaluate().isEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(EncryptionDetails), findsNothing);

    await tester.tapText('Cancel encryption');
    await tester.untilShown('End encryption?');
    server.clients
        .lastWhere((client) => client.nick == 'maya')
        .say(':lily!u@h NICK iris');
    await tester.until(() => find.text('End encryption?').evaluate().isEmpty);
    await leave(tester);
  });

  testWidgets('an encrypted contact stays in the list, also under a new nick '
      'and after a restart', (tester) async {
    final (server, iris) = await open(tester);
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    await tester.tapText('Accept');
    await untilLock(tester, 'Encrypted, not verified');
    server.clients
        .lastWhere((client) => client.nick == 'maya')
        .say(':iris!u@h NICK lily');
    Finder row(String name) => find.descendant(
      of: find.byType(ChannelListPane, skipOffstage: false),
      matching: find.text(name, skipOffstage: false),
      skipOffstage: false,
    );
    await tester.until(() => row('lily').evaluate().isNotEmpty);
    await tester.until(() => row('iris').evaluate().isEmpty);
    await tester.draw(other.disconnect());
    await tester.leave();
    await tester.open(folders);
    await untilLock(tester, 'Encryption stopped');
    await tester.until(() => row('lily').evaluate().isNotEmpty);
    expect(row('iris'), findsNothing);
    await tester.leave();
  });

  testWidgets('a verified person with another key stops the chat until we '
      'decide', (tester) async {
    await beTall(tester);
    final (server, iris) = await open(tester);
    String inRows(String number) =>
        '${number.substring(0, 19)}\n${number.substring(20)}';
    void offer() => iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    offer();
    await tester.tapText('Accept');
    await untilLock(tester, 'Encrypted, not verified');
    final before = (await tester.draw(iris.safetyNumber()))!;
    await tester.tap(lock('Encrypted, not verified'));
    await tester.untilShown(inRows(before));
    expect(find.text('Your fingerprint'), findsOneWidget);
    await tester.tapText('Mark as verified');
    await untilLock(tester, 'Encrypted and verified');
    await closeSheet(tester);

    iris.send(const CommandResetEncryptionIdentity());
    offer();
    await untilLock(tester, 'Encryption key changed');
    final after = (await tester.draw(iris.safetyNumber()))!;
    expect(after, isNot(before));
    await say(tester, 'not for a stranger');
    await tester.untilShown('Try again');
    expect(wasPlain(server, 'stranger'), isFalse);

    expect(find.text('Accept new key'), findsNothing);
    await tester.tapText('Verify…');
    await tester.untilShown(inRows(after));
    expect(find.text(inRows(before)), findsOneWidget);

    iris.send(const CommandResetEncryptionIdentity());
    offer();
    final last = (await tester.draw(iris.safetyNumber()))!;
    await tester.until(() => find.text(inRows(after)).evaluate().isEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Accept new key'), findsNothing);
    await tester.tapText('Verify…');
    await tester.untilShown(inRows(last));
    await tester.tapText('Accept new key');
    await untilLock(tester, 'Encrypted, not verified');
    await leave(tester);
  });
}
