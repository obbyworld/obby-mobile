import 'dart:math';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/channels/list_marks.dart';
import 'package:obby_mobile/features/chat/swipe_to_reply.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  bool shows(String text) =>
      find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  /// The app with #tea open, once it shows what [says] sends.
  Future<(ScriptedServer, ValueStore)> openTea(
    WidgetTester tester, {
    List<String> says = const [],
    void Function(ValueStore values)? change,
    bool Function(ScriptedClient client, String line)? answer,
  }) async {
    final server = await ScriptedServer.start(
      offers: 'message-tags',
      answer: answer,
    );
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) {
          values.of(Setting.openChat, server: 'one').value = '#tea';
          change?.call(values);
        },
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    says.forEach(server.clients.last.say);
    server.clients.last.say(':ada!u@h PRIVMSG #tea :that is all');
    await tester.until(() => shows('that is all'));
    return (server, values);
  }

  testWidgets('what ignored people say hides, and comes back', (tester) async {
    final (_, values) = await openTea(
      tester,
      says: [
        ':eve!u@bad.example PRIVMSG #tea :buy this',
        ':Eve!u@bad.example PART #tea :gone',
        ':bob!u@h PRIVMSG #tea :hello',
      ],
    );
    expect((shows('buy this'), shows('gone')), (true, true));
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    Future<int> found() async {
      final page = await startup.connections!['one']!.search(
        const HistorySearch(text: 'buy'),
      );
      return page.hits.length;
    }

    expect(await found(), 1);
    for (final pattern in ['eve!*@*', '*!*@bad.*']) {
      values.of(Setting.ignoreList).value = [pattern];
      await tester.until(() => !shows('buy this'));
      expect((shows('gone'), shows('hello')), (false, true));
      expect(await found(), 0);
      values.of(Setting.ignoreList).value = [];
      await tester.until(() => shows('buy this'));
    }
    await tester.leave();
  });

  testWidgets('ignored people stay out of the list, and never count', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) => values.of(Setting.ignoreList).value = ['eve!*@*'],
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    [
      ':eve!u@h INVITE maya #casino',
      ':eve!u@h PRIVMSG maya :psst',
      ':eve!u@h PRIVMSG #tea :maya: psst',
      ':bob!u@h PRIVMSG #tea :hello',
      ':bob!u@h PRIVMSG maya :maya: hi',
    ].forEach(server.clients.last.say);
    await tester.until(() => find.byType(ChatRow).evaluate().length > 1);
    await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
    expect(find.widgetWithText(ChatRow, 'bob'), findsOne);
    expect(find.widgetWithText(ChatRow, 'eve'), findsNothing);
    expect(shows('casino'), isFalse);
    expect(mark(ChatRow, '1'), findsOne);

    values.of(Setting.ignoreList).value = [];
    await tester.until(() => shows('eve'));
    await tester.leave();
  });

  /// What the row of [chat] says is unread.
  Unread unreadIn(String chat) {
    final marks = find.descendant(
      of: find.widgetWithText(ChatRow, chat),
      matching: find.byType(UnreadMark),
    );
    return switch (marks.evaluate().firstOrNull?.widget) {
      UnreadMark(:final unread, :final mentions) => (
        unread: unread,
        mentions: mentions,
      ),
      _ => (unread: 0, mentions: 0),
    };
  }

  testWidgets('a badge never counts ignored people, or what was deleted', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    await tester.open(
      await phoneOn(
        server.port,
        channels: ['#tea', '#milk'],
        change: (values) => values.of(Setting.ignoreList).value = ['eve!*@*'],
      ),
    );
    await tester.until(() => hasJoined(server, '#milk'));
    final seen = <int>[];
    Future<void> hear(List<String> nicks, {required int mentions}) async {
      for (final nick in nicks) {
        server.clients.last.say(':$nick!u@h PRIVMSG #milk :maya: hello');
      }
      await tester.until(() {
        seen.add(unreadIn('milk').mentions);
        return seen.last == mentions;
      });
    }

    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    for (var i = 0; i < 2; i++) {
      await hear(['eve', 'eve', 'bob', 'eve'], mentions: 1);
      await hear(['eve', 'eve', 'bob', 'bob'], mentions: 3);
      await startup.connections!.clearHistory();
      await hear([], mentions: 0);
    }
    expect(seen.reduce(max), 3);
    await tester.leave();
  });

  testWidgets('without highlights a mention is a message like any other', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) => values
          ..of(Setting.highlightMentions).value = false
          ..of(Setting.mentionWords).value = ['cake'],
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last
      ..say(':bob!u@h PRIVMSG #tea :maya: hello')
      ..say(':bob!u@h PRIVMSG #tea :who has cake?');
    await tester.until(() => unreadIn('tea') == (unread: 2, mentions: 0));
    values.of(Setting.highlightMentions).value = true;
    await tester.until(() => unreadIn('tea') == (unread: 2, mentions: 2));

    values.of(Setting.mentionWords).value = [];
    await tester.until(() => unreadIn('tea') == (unread: 2, mentions: 1));
    values.of(Setting.ignoreList).value = ['bob!*@h'];
    await tester.until(() => unreadIn('tea') == (unread: 0, mentions: 0));
    values.of(Setting.ignoreList).value = [];
    await tester.until(() => unreadIn('tea') == (unread: 2, mentions: 1));
    await tester.leave();
  });

  testWidgets('ignored people do not show up as typing', (tester) async {
    final (server, _) = await openTea(
      tester,
      change: (values) => values.of(Setting.ignoreList).value = ['eve!*@*'],
    );
    server.clients.last
      ..say('@+typing=active :eve!u@h TAGMSG #tea')
      ..say('@+typing=active :bob!u@h TAGMSG #tea');
    await tester.until(() => shows('typing'));
    expect((shows('bob'), shows('eve')), (true, false));
    await tester.leave();
  });

  testWidgets('who is ignored by where they come from is out everywhere', (
    tester,
  ) async {
    final (server, values) = await openTea(
      tester,
      answer: (client, line) {
        // Bob is there before us, and never says a word.
        if (line == 'WHO #tea') {
          client
            ..say(':irc.test 352 maya #tea u bad.example irc.test bob H :0 Bob')
            ..say(':irc.test 315 maya #tea :End');
        }
        return line == 'WHO #tea';
      },
      says: [
        ':ada!u@h JOIN #tea',
        ':eve!u@bad.example JOIN #tea',
        '@msgid=a :ada!u@h PRIVMSG #tea :who is it?',
        for (final (sender, emoji) in [
          ('ada!u@h', '👍'),
          ('eve!u@bad.example', '👎'),
          ('maya!u@h', '👎'),
          ('bob!u@bad.example', '🎉'),
        ])
          '@+reply=a;+draft/react=$emoji :$sender TAGMSG #tea',
      ],
      change: (values) =>
          values.of(Setting.ignoreList).value = ['*!*@bad.example'],
    );
    for (final (nick, host) in [
      ('eve', 'bad.example'),
      ('bob', 'bad.example'),
      ('ada', 'h'),
    ]) {
      server.clients.last
        ..say('@+typing=active :$nick!u@$host TAGMSG #tea')
        ..say(':$nick!u@$host INVITE maya #by-$nick');
    }
    server.clients.last.say(':eve!u@bad.example PRIVMSG maya :psst');
    server.clients.last.say(':ada!u@h PRIVMSG maya :hello');

    bool isRight() =>
        shows('\u2068ada\u2069 is typing') &&
        shows('👍 1') &&
        shows('👎 1') &&
        !shows('🎉');
    await tester.until(isRight);
    await tester.binding.handlePopRoute();
    await tester.until(
      () => find.widgetWithText(ChatRow, 'ada').evaluate().isNotEmpty,
    );
    await tester.until(() => shows('#by-ada') && !shows('#by-bob'));
    expect(shows('#by-eve'), isFalse);
    expect(find.widgetWithText(ChatRow, 'eve'), findsNothing);

    values.of(Setting.ignoreList).value = [];
    await tester.until(() => shows('#by-eve') && shows('#by-bob'));
    await tester.until(() => shows('👎 2') && shows('🎉 1'));
    await tester.leave();
  });

  testWidgets('a word of the reader marks a message, unless marks are off', (
    tester,
  ) async {
    final (_, values) = await openTea(
      tester,
      says: [':bob!u@h PRIVMSG #tea :who has cake?'],
      change: (values) => values.of(Setting.mentionWords).value = ['Cake'],
    );
    bool isMarked() => find
        .ancestor(
          of: find.textContaining('cake?', findRichText: true),
          matching: find.byWidgetPredicate(
            (it) => it is Container && it.decoration is BoxDecoration,
          ),
        )
        .evaluate()
        .isNotEmpty;
    await tester.until(isMarked);
    values.of(Setting.highlightMentions).value = false;
    await tester.until(() => !isMarked());
    await tester.leave();
  });

  testWidgets('each kind of event has a switch, and one hides them all', (
    tester,
  ) async {
    const events = {
      Setting.showJoinsParts: ':joe!u@h JOIN #tea',
      Setting.showNickChanges: ':kim!u@h NICK kimberly',
      Setting.showKicks: ':bob!u@h KICK #tea kicked :out',
      Setting.showQuits: ':quinn!u@h QUIT :sleep',
      Setting.showEvents: ':bob!u@h TOPIC #tea :Green tea only',
    };
    const texts = {
      Setting.showJoinsParts: ' joined',
      Setting.showNickChanges: 'is now known as',
      Setting.showKicks: ' kicked ',
      Setting.showQuits: ' quit',
      Setting.showEvents: 'changed the topic',
    };
    final (_, values) = await openTea(
      tester,
      says: [
        for (final nick in ['kim', 'kicked', 'quinn']) ':$nick!u@h JOIN #tea :',
        ...events.values,
      ],
      change: (values) => values.of(Setting.showJoinsParts).value = false,
    );
    expect(shows(' joined'), isFalse);
    values.of(Setting.showJoinsParts).value = true;
    for (final MapEntry(key: setting, value: text) in texts.entries) {
      await tester.until(() => shows(text));
      values.of(setting).value = false;
      await tester.until(() => !shows(text));
      values.of(setting).value = true;
    }
    values.of(Setting.showEvents).value = false;
    await tester.until(() => !texts.values.any(shows));
    expect(shows('that is all'), isTrue);
    await tester.leave();
  });

  testWidgets('markdown and the swipe to reply can be turned on and off', (
    tester,
  ) async {
    final (_, values) = await openTea(
      tester,
      says: ['@msgid=a :bob!u@h PRIVMSG #tea :this is **bold**'],
    );
    expect((shows('is bold'), shows('**')), (true, false));
    values.of(Setting.renderMarkdown).value = false;
    await tester.until(() => shows('**bold**'));

    expect(find.byType(SwipeToReply), findsNothing);
    values.of(Setting.swipeToReply).value = true;
    await tester.until(() => find.byType(SwipeToReply).evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('the server hears the away message and the quit message', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) => values
          ..of(Setting.awayMessage).value = 'out for lunch'
          ..of(Setting.quitMessage).value = 'good night',
      ),
    );
    List<String> heard() => server.clients.last.heard;
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.tapText('maya');
    await tester.tapText('Set yourself away');
    await tester.until(() => heard().any((it) => it.contains('AWAY')));
    expect(heard(), contains(endsWith('AWAY :out for lunch')));
    await tester.leave();
    await tester.runAsync(server.stop);
    expect(heard(), contains(endsWith('QUIT :good night')));
    expect(values.of(Setting.isEnabled, server: 'one').value, isTrue);
  });
}
