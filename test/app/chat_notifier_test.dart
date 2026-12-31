import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/chat_notifier.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import '../data/db/history_fixture.dart';
import '../engine/connected_session.dart';
import '../engine/engine_fixture.dart';
import 'live_app.dart';
import 'notification_shade.dart';

const _bob = '["one","bob"]';
const _encrypted = MessageEncryptionEncrypted();

final class _Stage {
  late final NotificationShade shade;
  late final Phone phone;
  late final Session session;
  late final Drafts drafts;
  late final int engine;

  /// Of whoever is bob now.
  String? account;

  /// How the server ends each message, or null for no answer at all.
  ObbyEvent? Function(int id) onSend = (id) => ObbyEventSendConfirmed(id: id);

  final List<Command> _commands = [];
  Iterable<String> get sent =>
      _commands.whereType<CommandSend>().map((command) => command.text);
  Iterable<int?> get marked =>
      _commands.whereType<CommandMarkRead>().map((command) => command.atMs);

  ValueStore get values => phone.values;

  static Future<_Stage> open(WidgetTester tester) async {
    final stage = _Stage()..shade = NotificationShade(tester);
    final (phone, session) = await connectedSession(
      tester,
      onSetUp: (id) => stage.engine = id,
      onSend: stage._answer,
      onRead: (call) => switch (call) {
        Read<bool>() => true,
        Read<Person>() => Person(
          nick: 'bob',
          account: stage.account,
          bot: false,
          operator: false,
          metadata: const {},
        ),
        _ => null,
      },
    );
    stage
      ..phone = phone
      ..session = session
      ..drafts = phone.openDrafts();
    session.handle(KeysLoaded(stage.engine));
    phone.values.of(Setting.showNotifications).value = true;
    final notifier = ChatNotifier(
      session,
      phone.values,
      stage.drafts,
      [phone.disk.read, phone.memory.read],
      {},
      isLookingAt: (_, _) => false,
    );
    onPress(notifier.press);
    addTearDown(() {
      onPress((_) async => true);
      notifier.dispose(isGone: false);
    });
    return stage;
  }

  List<ObbyEvent> _answer(Command command) {
    _commands.add(command);
    return switch (command) {
      CommandWhois(:final nick) => [
        ObbyEventModelChanged(change: ModelChangeWhoisReceived(nick: nick)),
      ],
      CommandSend(:final id) => [?onSend(id)],
      _ => const [],
    };
  }

  Future<void> hear(ChatMessage message, {String chat = 'bob'}) async {
    final saved = await phone.memory.save([message], chat: session.keyOf(chat));
    session.handle(HistorySaved(engine, [saved!], null));
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an encrypted chat only says that something came', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    await stage.hear(said('the secret', at: 5, encryption: _encrypted));
    await tester.until(() => shown.isNotEmpty);
    expect(shown[_bob]!.says, ['bob: New message']);

    // The other end stopped to encrypt, and the disk keeps the chat again.
    expect(await stage.shade.press(_bob, answer: 'my secret'), isTrue);
    expect(stage.sent, isEmpty);
    expect(shown[_bob]!.note, 'Not sent');
    expect(shown[_bob]!.says, ['bob: New message']);
    expect(stage.drafts.read('one', 'bob').text, 'my secret');
    await stage.values.file.save();
    expect('${stage.values.file.content}', isNot(contains('my secret')));
  });

  testWidgets('what only some people read has no answer for all', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    for (final (chat, message) in [
      ('#tea', said('psst', at: 5, mentionsMe: true, recipient: '@#tea')),
      ('bob', said('psst', at: 5, context: '#tea')),
      ('eve', said('hello', at: 5, by: 'eve')),
    ]) {
      await stage.hear(message, chat: chat);
      await tester.until(() => shown.containsKey('["one","$chat"]'));
      expect(shown['["one","$chat"]']!.canAnswer, chat == 'eve');
    }
  });

  testWidgets('an answer goes to nobody else who has the nick', (tester) async {
    final stage = await _Stage.open(tester);
    final shade = stage.shade;
    await stage.hear(said('tea?', at: 5, account: 'bob'));
    await tester.until(() => shade.shown.isNotEmpty);
    stage.account = 'eve';
    await shade.press(_bob, answer: 'to bob', id: 'other');
    stage.account = null;
    const old = Duration(minutes: 3);
    await shade.press(_bob, answer: 'too late', id: 'old', ago: old);
    expect(stage.sent, isEmpty);
    expect(shade.shown[_bob]!.note, 'Not sent');
    expect(stage.drafts.read('one', 'bob').text, contains('too late'));

    // Not every server knows accounts.
    await shade.press(_bob, answer: 'yes', id: 'new');
    expect(stage.sent, ['yes']);
  });

  testWidgets('what came after the notification stays unread', (tester) async {
    final stage = await _Stage.open(tester);
    final shade = stage.shade;
    await stage.hear(said('one', at: 5));
    await tester.until(() => shade.shown.isNotEmpty);
    final about = shade.shown[_bob]!.about;
    await stage.hear(said('two', at: 9));
    await tester.until(() => shade.shown[_bob]!.says.length == 2);
    await shade.press(_bob, about: about);
    await shade.press(_bob, about: about, answer: 'yes', id: 'answer');
    expect(stage.marked, [5, 5]);
  });

  testWidgets('an answer that may have left goes out only once', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final shade = stage.shade;
    await stage.hear(said('tea?', at: 5));
    await tester.until(() => shade.shown.isNotEmpty);
    late String disk;
    stage.onSend = (id) {
      disk = File('${stage.phone.folder.path}/values.json').readAsStringSync();
      return ObbyEventSendFailed(
        id: id,
        reason: const SendFailureDisconnected(),
      );
    };
    for (var time = 0; time < 2; time++) {
      expect(await shade.press(_bob, answer: 'yes'), isTrue);
      expect(shade.shown[_bob]!.note, contains('did not say'));
    }
    expect(stage.sent, ['yes']);
    expect(disk, contains('"sentAnswers":["press"]'));
    expect(stage.marked, isEmpty);

    stage.onSend = (id) =>
        ObbyEventSendFailed(id: id, reason: const SendFailureTooLong());
    await shade.press(_bob, answer: 'no', id: 'next');
    expect(shade.shown[_bob]!.note, 'Not sent');
  });

  testWidgets('another account takes the notifications away', (tester) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    await stage.hear(said('tea?', at: 5));
    await tester.until(() => shown.isNotEmpty);
    stage.values.of(Setting.account, server: 'one').value = 'maya';
    await tester.until(() => shown.isEmpty);
  });

  testWidgets('a flood stays small and quiet', (tester) async {
    final stage = await _Stage.open(tester);
    final shade = stage.shade;
    for (final at in [1000, 2000, 3000, 7000]) {
      await stage.hear(said('$at', at: 60000 + at));
      await tester.until(
        () => shade.shown[_bob]?.says.lastOrNull == 'bob: $at',
      );
    }
    expect(shade.sounds, 2);
    for (var chat = 0; chat < 20; chat++) {
      await stage.hear(said('hi', at: 90000, by: 'b$chat'), chat: 'b$chat');
      await tester.until(() => shade.shown.containsKey('["one","b$chat"]'));
    }
    await tester.until(() => shade.shown.length == 20);
    expect(shade.shown, isNot(contains(_bob)));
  });

  testWidgets('a notification follows a new name', (tester) async {
    final stage = await _Stage.open(tester);
    final shade = stage.shade;
    await stage.hear(said('tea?', at: 5));
    await tester.until(() => shade.shown.isNotEmpty);
    await stage.phone.memory.write.renameChat(
      stage.session.keyOf('bob'),
      stage.session.fold('robert'),
    );
    stage.session.handle(
      Happened(stage.engine, const [
        ObbyEventModelChanged(
          change: ModelChangeNickChanged(from: 'bob', to: 'robert'),
        ),
      ]),
    );
    await tester.until(() => shade.shown.containsKey('["one","robert"]'));
    expect(shade.shown, hasLength(1));
    expect(shade.sounds, 1);
  });
}
