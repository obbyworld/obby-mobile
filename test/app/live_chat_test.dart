import 'dart:async';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/chat/chat_view.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/ui/timeline/timeline_jump_buttons.dart';
import 'package:obby_mobile/ui/timeline/timeline_scrubber.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  void openTea(ValueStore values) =>
      values.of(Setting.openChat, server: 'one').value = '#tea';

  Finder said(String text) =>
      find.textContaining(text, findRichText: true).hitTestable();

  testWidgets('the open chat shows what was said and what comes, '
      'and all of it after a restart', (tester) async {
    final tea = HistoryServer()..add(130);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: tea.answer,
    );
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 130').evaluate().isNotEmpty);
    server.clients.last.say(':bob!u@h PRIVMSG #tea :fresh');
    await tester.until(() => said('fresh').evaluate().isNotEmpty);

    var flings = 0;
    while (said('beginning').evaluate().isEmpty) {
      expect(flings++, lessThan(60));
      await tester.fling(find.byType(ChatView), const Offset(0, 500), 4000);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.leave();
    await server.stop();

    await tester.open(folders);
    await tester.until(() => said('line 1').evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('a setting may change while a chat opens', (tester) async {
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: (HistoryServer()..add(3)).answer,
    );
    final values = await tester.open(
      await phoneOn(server.port, channels: ['#tea', '#cats'], change: openTea),
    );
    await tester.until(() => said('line 3').evaluate().isNotEmpty);
    await tester.tap(find.text('cats').last);
    await tester.pump();
    values.of(Setting.renderMarkdown).value = false;
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.leave();
  });

  testWidgets('a quote leads to a message that only the server has', (
    tester,
  ) async {
    final tea = HistoryServer()..add(400);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: tea.answer,
    );
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() => said('line 400').evaluate().isNotEmpty);
    server.clients.last.say(
      '@msgid=a;+draft/reply=m20 :bob!u@h PRIVMSG #tea :as I said',
    );
    await tester.until(() => said('as I said').evaluate().isNotEmpty);
    await tester.tap(find.byType(ReplyQuote));
    await tester.until(() => said('line 20').evaluate().isNotEmpty);
    expect(said('line 400'), findsNothing);
    await tester.tap(find.byType(TimelineJumpButtons));
    await tester.until(() => said('as I said').evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('the thumb goes to the oldest message we have, and back', (
    tester,
  ) async {
    final tea = HistoryServer()..add(90);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: tea.answer,
    );
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() => said('line 90').evaluate().isNotEmpty);
    await tester.drag(said('line 85'), const Offset(0, 200));
    final thumb = find.byKey(TimelineScrubber.thumbKey);
    await tester.until(() => thumb.hitTestable().evaluate().isNotEmpty);
    await tester.drag(find.byType(ChatView), const Offset(0, -400));
    await tester.pump();
    final track = tester.getRect(find.byType(TimelineScrubber));
    expect(tester.getRect(thumb).bottom, closeTo(track.bottom, 20));
    await tester.drag(thumb, const Offset(0, -900));
    await tester.until(() => said('line 1').evaluate().isNotEmpty);
    await tester.drag(thumb, const Offset(0, 900));
    await tester.until(() => said('line 90').evaluate().isNotEmpty);
    await tester.leave();
  });

  testWidgets('says why the server did not delete a message', (tester) async {
    final tea = HistoryServer()..add(1);
    final server = await ScriptedServer.start(
      offers: '${HistoryServer.offers} draft/message-redaction',
      answer: (client, line) {
        if (!line.contains('REDACT')) return tea.answer(client, line);
        client.say(':irc.test FAIL REDACT REDACT_FORBIDDEN #tea m1 :Too late');
        return true;
      },
    );
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() => said('line 1').evaluate().isNotEmpty);
    server.clients.last.say('@msgid=own :maya!u@h PRIVMSG #tea :a typo');
    await tester.until(() => said('a typo').evaluate().isNotEmpty);
    await tester.longPress(said('a typo'));
    for (var i = 0; i < 2; i++) {
      await tester.until(() => find.text('Delete').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Delete').last);
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.until(() => said('Too late').evaluate().isNotEmpty);
    expect(said('a typo'), findsOneWidget);
    await tester.leave();
  });

  testWidgets('a reply waits in its chat over a restart, then goes out', (
    tester,
  ) async {
    final tea = HistoryServer()..add(3);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: tea.answer,
    );
    final folders = await phoneOn(server.port, change: openTea);
    await tester.open(folders);
    await tester.until(() => said('line 2').evaluate().isNotEmpty);
    await tester.longPress(said('line 2'));
    await tester.until(() => find.text('Reply').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Reply'));
    await tester.until(() => find.byType(ReplyQuote).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), 'about the second');
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.leave();

    await tester.open(folders);
    await tester.until(() => find.byType(ReplyQuote).evaluate().isNotEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('about the second'), findsOne);
    await tester.until(() => hasJoined(server, '#tea'));
    await tester.tap(find.byTooltip('Send message'));
    await tester.until(
      () => server.clients.last.heard.any(
        (line) =>
            line.contains('+draft/reply=m2') &&
            line.endsWith('PRIVMSG #tea :about the second'),
      ),
    );
    await tester.until(() => said('about the second').evaluate().isNotEmpty);
    expect(find.byType(EditableText), findsOne);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.leave();
  });

  testWidgets('a message that was refused can go away', (tester) async {
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: (client, line) {
        if (!line.contains('PRIVMSG')) return line.contains('CHATHISTORY');
        client.say(':irc.test 404 maya #tea :Cannot send to channel (+m)');
        return true;
      },
    );
    await tester.open(await phoneOn(server.port, change: openTea));
    await tester.until(() => hasJoined(server, '#tea'));
    final session = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .connections!['one']!;
    await session.untilRegistered();
    unawaited(session.say('#tea', 'hello?'));
    await tester.until(() => said('(+m)').evaluate().isNotEmpty);
    await tester.tap(find.text('Delete'));
    await tester.until(() => said('hello?').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a message that encryption holds back stays, with its reason', (
    tester,
  ) async {
    final server = await ScriptedServer.start(offers: 'message-tags');
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = 'bob',
      ),
    );
    await tester.until(() => hasJoined(server, '#tea'));
    final session = tester
        .state<ObbyAppState>(find.byType(ObbyApp))
        .startup!
        .connections!['one']!;
    await tester.until(() => session.keys.value == .ready);
    session.send(
      const CommandEncryption(nick: 'bob', action: EncryptionActionStart()),
    );
    await tester.until(
      () => session.targets.value.any(
        (it) => it.encryption is EncryptionStateNegotiating,
      ),
    );
    await tester.enterText(find.byType(TextField), '/me trusts only bob');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Send message'));
    for (var i = 0; i < 2; i++) {
      await tester.until(
        () => said('this chat is not encrypted yet').evaluate().isNotEmpty,
      );
      expect(said('trusts only bob'), findsOne);
      await tester.tap(find.text('Try again'));
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.until(() => said('trusts only bob').evaluate().length == 1);
    expect(
      server.clients.last.heard.where(
        (line) => line.contains('trusts only bob'),
      ),
      isEmpty,
    );
    await tester.leave();
  });
}
