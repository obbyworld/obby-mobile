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
import '../features/chat/composer/composer_fixture.dart' show targetOf;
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

  /// Whether the engine lets us save the chats.
  bool isKept = true;
  DateTime now = DateTime(2026);

  /// How the server ends each message, or null for no answer at all.
  ObbyEvent? Function(int id) onSend = (id) => ObbyEventSendConfirmed(id: id);

  final List<Command> _commands = [];
  Iterable<String> get sent =>
      _commands.whereType<CommandSend>().map((command) => command.text);
  Iterable<int?> get marked =>
      _commands.whereType<CommandMarkRead>().map((command) => command.atMs);

  ValueStore get values => phone.values;

  /// The phone still shows the notification of [left] from an earlier run.
  static Future<_Stage> open(WidgetTester tester, {String? left}) async {
    final stage = _Stage()..shade = NotificationShade(tester);
    if (left != null) {
      stage.shade.shown[_bob] = (
        channel: null,
        network: '',
        hidden: '',
        says: const ['bob: from before'],
        note: 'Not sent',
        about: left,
        canAnswer: true,
      );
    }
    final (phone, session) = await connectedSession(
      tester,
      onSetUp: (id) => stage.engine = id,
      onSend: stage._answer,
      onRead: (call) => switch (call) {
        Read<bool>() => stage.isKept,
        Read<List<TargetSummary>>() => [targetOf('#rules', mayWrite: false)],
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
    stage.start();
    return stage;
  }

  /// Also what a later run does after this one was stopped.
  void start() {
    final notifier = ChatNotifier(
      session,
      phone.values,
      drafts,
      [phone.disk.read, phone.memory.read],
      ShownNotifications(),
      isLookingAt: (_, _) => false,
      now: () => now,
    );
    onPress(notifier.press);
    addTearDown(() {
      onPress((_) async => true);
      notifier.dispose(isGone: false);
    });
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
    expect(shown[_bob]!.note, 'Not sent. Open the chat and write it again');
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

  testWidgets('an answer in the draft does not go out in a later run', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    await stage.hear(said('tea?', at: 5, account: 'bob'));
    await tester.until(() => shown.isNotEmpty);
    stage.account = 'eve';
    await stage.shade.press(_bob, answer: 'yes');
    stage
      ..account = 'bob'
      ..start();
    await stage.shade.press(_bob, answer: 'yes');
    expect(stage.sent, isEmpty);
    expect(stage.drafts.read('one', 'bob').text, 'yes');
    expect(shown[_bob]!.note, 'Not sent');
  });

  testWidgets('a later run says what became of an answer', (tester) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    stage.values.of(Setting.keepHistory).value = false;
    await stage.hear(said('tea?', at: 5, account: 'bob'));
    await tester.until(() => shown.isNotEmpty);
    stage.account = 'eve';
    await stage.shade.press(_bob, answer: 'since yesterday', id: 'held');
    stage
      ..account = 'bob'
      ..onSend = (id) =>
          ObbyEventSendFailed(id: id, reason: const SendFailureDisconnected());
    await stage.shade.press(_bob, answer: 'yes', id: 'sent');
    stage.onSend = (id) =>
        ObbyEventSendFailed(id: id, reason: const SendFailureTooLong());
    await stage.shade.press(_bob, answer: 'long', id: 'refused');
    stage.start();
    await stage.shade.press(_bob, answer: 'yes', id: 'sent');
    expect(shown[_bob]!.note, contains('did not say'));
    await stage.shade.press(_bob, answer: 'long', id: 'refused');
    expect(shown[_bob]!.note, 'Not sent');

    // What only the memory had is gone by then.
    stage.drafts.forgetChat('one', 'bob');
    await stage.shade.press(_bob, answer: 'since yesterday', id: 'held');
    expect(shown[_bob]!.note, 'Not sent');
    expect(shown[_bob]!.says.last, 'me: since yesterday');
    expect(stage.sent, ['yes', 'long']);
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
    await stage.hear(said('hi', at: 1, own: true));
    for (final at in [1000, 2000, 3000, 7000]) {
      stage.now = stage.now.add(const Duration(seconds: 2));
      await stage.hear(said('$at', at: 60000 + at));
      await tester.until(
        () => shade.shown[_bob]?.says.lastOrNull == 'bob: $at',
      );
    }
    expect(shade.sounds, 2);
    await stage.hear(said('hi', at: 90000, mentionsMe: true), chat: '#tea');
    await tester.until(() => shade.shown.length == 2);
    for (var chat = 0; chat < 20; chat++) {
      await stage.hear(said('hi', at: 90000, by: 'b$chat'), chat: 'b$chat');
      await tester.until(() => shade.shown.containsKey('["one","b$chat"]'));
    }
    await tester.until(() => shade.shown.length == 20);
    expect(shade.shown, contains(_bob));
    expect(shade.shown, contains('["one","#tea"]'));
    expect(shade.shown, isNot(contains('["one","b0"]')));
    expect(shade.sounds, 2);
  });

  testWidgets('one from an earlier run stays until the chat is read', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, left: '["one","bob",5,true,null]');
    final shown = stage.shade.shown;
    stage.isKept = false;
    await stage.hear(said('hello', at: 9, by: 'eve'), chat: 'eve');
    await tester.until(() => shown.length == 2);
    await stage.shade.press('["one","eve"]');
    expect(shown[_bob]!.says, ['bob: from before']);
    expect(shown[_bob]!.note, 'Not sent');

    final bob = stage.session.keyOf('bob');
    await stage.phone.memory.write.markRead(bob, 5);
    stage.session.handle(
      HistorySaved(stage.engine, [
        (chat: bob, added: const [], edited: const []),
      ], null),
    );
    await tester.until(() => !shown.containsKey(_bob));
  });

  testWidgets('one from an earlier run goes when a saved chat has no news', (
    tester,
  ) async {
    final stage = await _Stage.open(tester, left: '["one","bob",5,false,null]');
    await tester.until(() => stage.shade.shown.isEmpty);
  });

  testWidgets('a press that the system runs twice answers once', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    await stage.hear(said('tea?', at: 5));
    await tester.until(() => stage.shade.shown.isNotEmpty);
    Future<List<bool>> twice(String answer) => [
      for (var run = 0; run < 2; run++)
        stage.shade.press(_bob, answer: answer, id: answer),
    ].wait;
    await twice('/away');
    expect(stage.drafts.read('one', 'bob').text, '/away');
    await twice('yes');
    expect(stage.sent, ['yes']);
  });

  testWidgets('a chat where we may not write is marked as read', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    const rules = '["one","#rules"]';
    await stage.hear(said('hi', at: 5, mentionsMe: true), chat: '#rules');
    await tester.until(() => stage.shade.shown.isNotEmpty);
    expect(await stage.shade.press(rules), isTrue);
    expect(stage.marked, [5]);
  });

  testWidgets('an answer that nobody saves stays beside its note', (
    tester,
  ) async {
    final stage = await _Stage.open(tester);
    final shown = stage.shade.shown;
    stage.values.of(Setting.keepHistory).value = false;
    await stage.hear(said('tea?', at: 5, account: 'bob'));
    await tester.until(() => shown.isNotEmpty);
    stage.account = 'eve';
    await stage.shade.press(_bob, answer: 'to bob');
    expect(shown[_bob]!.says, ['bob: tea?', 'me: to bob']);
    expect(shown[_bob]!.note, 'Not sent');
    await stage.hear(said('hello?', at: 9));
    await tester.until(() => shown[_bob]!.says.length == 3);
    expect(shown[_bob]!.says.last, 'me: to bob');
    expect(shown[_bob]!.note, 'Not sent');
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
