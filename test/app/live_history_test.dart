import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';

import '../data/db/history_fixture.dart';
import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';
import 'saved_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  bool shows(String text) =>
      find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  /// Looks through every file, with the pages that SQLite no longer uses.
  bool isOnDisk(AppFolders folders, String text) => folders.settings
      .listSync(recursive: true)
      .whereType<File>()
      .any((file) => latin1.decode(file.readAsBytesSync()).contains(text));

  Future<(ScriptedServer, ValueStore, AppFolders)> openTea(
    WidgetTester tester, {
    Future<void> Function(AppFolders folders)? before,
    String? offers,
    bool Function(ScriptedClient client, String line)? answer,
  }) async {
    final server = await ScriptedServer.start(offers: offers, answer: answer);
    final folders = await phoneOn(
      server.port,
      channels: ['#tea', '#milk'],
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    await before?.call(folders);
    final values = await tester.open(folders);
    await tester.until(() => hasJoined(server, '#milk'));
    return (server, values, folders);
  }

  Future<void> openHistoryGroup(WidgetTester tester) async {
    await tester.tapText('maya');
    await tester.tapText('Settings');
    await tester.untilShown('Privacy');
    await tester.ensureVisible(find.text('Privacy'));
    await tester.tapText('History');
    await tester.until(() => shows(' used'));
  }

  testWidgets('clearing takes every message off the disk and the screen', (
    tester,
  ) async {
    final (server, _, folders) = await openTea(tester);
    final client = server.clients.last
      ..say(':ada!u@h PRIVMSG #tea :zanzibar in tea')
      ..say(':ada!u@h PRIVMSG #milk :maya: zanzibar in milk');
    await tester.until(() => shows('zanzibar in tea'));
    await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
    await tester.until(() => isOnDisk(folders, 'zanzibar'));

    await openHistoryGroup(tester);
    await tester.tapText('Clear history');
    expect(shows('Delete all messages'), isTrue);
    await tester.tapText('Cancel');
    expect(isOnDisk(folders, 'zanzibar'), isTrue);

    await tester.tapText('Clear history');
    await tester.tapText('Clear history', of: FilledButton);
    await tester.until(() => !isOnDisk(folders, 'zanzibar'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    if (find.text('Search settings').evaluate().isNotEmpty) {
      await tester.binding.handlePopRoute();
    }
    await tester.until(() => shows('maya') && !shows('Search settings'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shows('zanzibar'), isFalse);

    client
      ..say(':ada!u@h PRIVMSG #tea :a new start')
      ..say(':ada!u@h PRIVMSG #milk :maya: fresh');
    await tester.until(() => shows('a new start'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.until(() => mark(ChatRow, '1').evaluate().isNotEmpty);
    await tester.leave();
    expect(isOnDisk(folders, 'zanzibar'), isFalse);
  });

  testWidgets('clears after the phone turned with the question open', (
    tester,
  ) async {
    final (server, _, folders) = await openTea(tester);
    server.clients.last.say(':ada!u@h PRIVMSG #tea :zanzibar');
    await tester.until(() => isOnDisk(folders, 'zanzibar'));
    await openHistoryGroup(tester);
    await tester.tapText('Clear history');
    final view = tester.view;
    view.physicalSize = view.physicalSize.flipped;
    addTearDown(view.resetPhysicalSize);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapText('Clear history', of: FilledButton);
    await tester.until(() => !isOnDisk(folders, 'zanzibar'));
    await tester.leave();
  });

  for (final closesFirst in [true, false]) {
    testWidgets('a private chat that is cleared and closed leaves nothing, '
        'closed first: $closesFirst', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (server, _, folders) = await openTea(
        tester,
        offers: 'server-time message-tags draft/read-marker',
      );
      final row = find.widgetWithText(ChatRow, 'quentin');
      Future<void> close() async {
        await tester.longPress(row);
        await tester.tapText('Close conversation');
        await tester.until(() => row.evaluate().isEmpty);
      }

      Future<void> clear() async {
        await openHistoryGroup(tester);
        await tester.tapText('Clear history');
        await tester.tapText('Clear history', of: FilledButton);
        await tester.until(() => !isOnDisk(folders, 'zanzibar'));
        await tester.binding.handlePopRoute();
        await tester.until(() => !shows('Search settings'));
      }

      server.clients.last.say(':quentin!u@h PRIVMSG maya :zanzibar');
      await tester.until(() => row.evaluate().isNotEmpty);
      await tester.tap(row);
      await tester.until(() => shows('zanzibar'));
      await tester.enterText(find.byType(TextField).last, 'casablanca');
      await tester.until(() => isOnDisk(folders, 'casablanca'));
      await tester.until(() => isOnDisk(folders, 'zanzibar'));
      for (final act in closesFirst ? [close, clear] : [clear, close]) {
        await act();
      }
      await tester.until(() => !isOnDisk(folders, 'quentin'));
      expect(isOnDisk(folders, 'casablanca'), isFalse);

      // Another device reads the chat, which the engine still knows.
      server.clients.last
        ..say(
          ':irc.test MARKREAD quentin '
          'timestamp=${DateTime.now().toUtc().toIso8601String()}',
        )
        ..say(':ada!u@h PRIVMSG #tea :marrakesh');
      await tester.until(() => isOnDisk(folders, 'marrakesh'));
      await tester.until(() => !isOnDisk(folders, 'quentin'));
      await tester.leave();
      expect(isOnDisk(folders, 'quentin'), isFalse);

      await tester.open(folders);
      await tester.until(
        () => server.clients.length > 1 && hasJoined(server, '#milk'),
      );
      expect(row, findsNothing);
      server.clients.last.say(':quentin!u@h PRIVMSG maya :tangier');
      await tester.until(() => row.evaluate().isNotEmpty);
      await tester.leave();
    });
  }

  testWidgets('a closed chat stays closed when the server names it after a '
      'restart', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var isLater = false;
    var pages = 0;
    const said =
        '@batch=b;time=2026-03-02T09:00:00.000Z;msgid=a '
        ':quentin!u@h PRIVMSG maya :zanzibar';
    final (server, _, folders) = await openTea(
      tester,
      offers:
          'draft/chathistory batch server-time message-tags draft/read-marker',
      answer: (client, line) {
        final [command, ...params] = line.split(' ');
        if (command != 'CHATHISTORY') return false;
        final [how, name, ...] = params;
        final isList = how == 'TARGETS';
        final kind = isList ? 'draft/chathistory-targets' : 'chathistory $name';
        client.say(':irc.test BATCH +b $kind');
        if (isLater && isList) {
          client.say(
            '@batch=b :irc.test CHATHISTORY TARGETS quentin '
            '2026-03-02T09:00:00.000Z',
          );
        } else if (isLater && name == 'quentin') {
          pages++;
          client.say(said);
        }
        client.say(':irc.test BATCH -b');
        return true;
      },
    );
    final row = find.widgetWithText(ChatRow, 'quentin');
    server.clients.last.say(said.replaceFirst('batch=b;', ''));
    await tester.until(() => row.evaluate().isNotEmpty);
    await tester.longPress(row);
    await tester.tapText('Close conversation');
    await tester.until(() => row.evaluate().isEmpty);
    await tester.leave();
    await tester.draw(folders.history.delete());

    isLater = true;
    await tester.open(folders);
    final app = tester.state<ObbyAppState>(find.byType(ObbyApp));
    await tester.until(() => app.startup?.connections != null);
    final session = app.startup!.connections!['one']!;
    await tester.until(() => pages > 0 && session.isCaughtUp.value);
    await tester.until(
      () => !session.targets.value.any((it) => it.name == 'quentin'),
    );
    expect(row, findsNothing);
    server.clients.last.say(':quentin!u@h PRIVMSG maya :tangier');
    await tester.until(() => row.evaluate().isNotEmpty);
    await tester.leave();
  });

  for (final isSaved in [true, false]) {
    testWidgets('a closed chat has its row again once we open it, '
        'saved: $isSaved', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (server, _, folders) = await openTea(
        tester,
        before: isSaved
            ? null
            : (folders) => saveValues(
                folders,
                (values) => values.of(Setting.keepHistory).value = false,
              ),
      );
      final row = find.widgetWithText(ChatRow, 'Quentin');
      Future<void> close() async {
        await tester.longPress(row);
        await tester.tapText('Close conversation');
        await tester.until(() => row.evaluate().isEmpty);
      }

      Future<void> openAgain() async {
        await tester.tap(find.byTooltip('Open private chat'));
        await tester.untilShown('Nickname');
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Quentin',
        );
        await tester.tapText('Open private chat', of: FilledButton);
        await tester.until(() => row.evaluate().isNotEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(row, findsOneWidget);
      }

      server.clients.last.say(':Quentin!u@h PRIVMSG maya :zanzibar');
      await tester.until(() => row.evaluate().isNotEmpty);
      await close();
      await tester.pump(const Duration(seconds: 1));
      await openAgain();
      await tester.until(() => shows('zanzibar'));

      await close();
      await openAgain();
      await close();
      await tester.leave();
      if (!isSaved) return;

      await tester.open(folders);
      await tester.until(
        () => server.clients.length > 1 && hasJoined(server, '#milk'),
      );
      expect(row, findsNothing);
      await openAgain();
      await tester.until(() => shows('zanzibar'));
      await tester.leave();
    });
  }

  testWidgets('what we send shows, also while we read further up', (
    tester,
  ) async {
    final (server, _, _) = await openTea(tester);
    for (var i = 0; i < 60; i++) {
      server.clients.last.say(':ada!u@h PRIVMSG #tea :line $i');
    }
    await tester.until(() => shows('line 59'));
    await tester.drag(find.textContaining('line 5').last, const Offset(0, 900));
    await tester.until(() => !shows('line 59'));
    await tester.enterText(find.byType(TextField), 'casablanca');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Send message'));
    await tester.until(() => shows('casablanca'));
    await tester.leave();
  });

  testWidgets('without the setting nothing new is saved', (tester) async {
    final (server, values, folders) = await openTea(tester);
    final client = server.clients.last..say(':ada!u@h PRIVMSG #tea :zanzibar');
    await tester.until(() => isOnDisk(folders, 'zanzibar'));
    values.of(Setting.keepHistory).value = false;
    client.say(':ada!u@h PRIVMSG #tea :casablanca');
    await tester.until(() => shows('casablanca'));
    await tester.leave();
    expect(isOnDisk(folders, 'casablanca'), isFalse);
    expect(isOnDisk(folders, 'zanzibar'), isTrue);
  });

  testWidgets('a lower limit asks, and then deletes the oldest messages', (
    tester,
  ) async {
    final (_, values, folders) = await openTea(
      tester,
      before: (folders) async {
        final store = await HistoryStore.open(folders.history);
        final filler = 'x' * 1024 * 1024;
        for (var i = 0; i < 110; i++) {
          await store.save([said(i == 0 ? 'zanzibar' : filler, at: i)]);
        }
        await store.closeForAll();
      },
    );
    await openHistoryGroup(tester);
    await tester.tapText('500 MB');
    await tester.tapText('250 MB');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsNothing);
    expect(values.of(Setting.historyLimitMb).value, 250);

    await tester.tapText('250 MB');
    await tester.tapText('100 MB');
    await tester.untilShown('Delete the oldest messages?');
    await tester.tapText('Cancel');
    expect(values.of(Setting.historyLimitMb).value, 250);
    expect(isOnDisk(folders, 'zanzibar'), isTrue);

    await tester.tapText('250 MB');
    await tester.tapText('100 MB');
    await tester.tapText('Delete', of: FilledButton);
    await tester.until(() => !isOnDisk(folders, 'zanzibar'));
    expect(values.of(Setting.historyLimitMb).value, 100);
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    final used = startup.connections!.historyBytes;
    await tester.until(() => used.value! < 100 * 1024 * 1024);
    expect(used.value, greaterThan(50 * 1024 * 1024));
    await tester.leave();
  });
}
