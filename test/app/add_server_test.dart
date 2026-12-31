import 'dart:convert';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/servers/server_form.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';
import 'saved_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<ValueStore> openForm(WidgetTester tester, AppFolders folders) async {
    final values = await tester.open(folders);
    await tester.tap(find.byTooltip('Add Server'));
    await tester.until(() => field('Server Host').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    return values;
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    // The field with the keyboard scrolls into view first.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(button);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a server that we add connects and opens', (tester) async {
    final server = await ScriptedServer.start();
    final folders = newFolders();
    final values = await openForm(tester, folders);
    await tester.enterText(field('Server Host'), 'localhost:${server.port}');
    await tester.enterText(field('Network Name'), 'My tea house');
    await tester.enterText(field('Nickname'), 'ma ya!');
    await tap(tester, find.text('Encrypt the connection'));
    expect(find.textContaining('Not encrypted.'), findsOneWidget);
    await tap(tester, find.text('Connect'));
    await tester.until(
      () => server.clients.lastOrNull?.heard.contains('NICK maya') ?? false,
    );
    await tester.until(() => find.byType(ServerForm).evaluate().isEmpty);
    expect(find.text('My tea house'), findsWidgets);
    final id = values.of(Setting.servers).value.single;
    expect(values.of(Setting.openServer).value, id);
    expect(values.of(Setting.allowsPlainText, server: id).value, isFalse);
    await tester.leave();
  });

  testWidgets('Enter in the last field connects as the button does', (
    tester,
  ) async {
    final values = await openForm(tester, newFolders());
    await tester.enterText(field('Nickname'), 'maya');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Server host is required'), findsOneWidget);
    await tester.enterText(field('Server Host'), 'irc.example.test');
    await tester.enterText(field('Nickname'), 'maya');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.until(() => values.of(Setting.servers).value.isNotEmpty);
    await tester.until(() => find.byType(ServerForm).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a wrong address says so and nothing is saved', (tester) async {
    final values = await openForm(tester, newFolders());
    await tap(tester, find.text('Connect'));
    expect(find.text('Server host is required'), findsOneWidget);
    await tester.enterText(field('Server Host'), 'https://example.org');
    await tester.enterText(field('Nickname'), '');
    await tap(tester, find.text('Connect'));
    expect(find.text('Enter an address like irc.example.org'), findsOneWidget);
    expect(find.text('Nickname is required'), findsOneWidget);
    expect(values.of(Setting.servers).value, isEmpty);
    await tester.leave();
  });

  testWidgets('a password goes out unencrypted only after a clear yes', (
    tester,
  ) async {
    const password = 'open sesame';
    final server = await ScriptedServer.start();
    final folders = newFolders();
    final values = await openForm(tester, folders);
    await tester.enterText(
      field('Server Host'),
      'irc://localhost:${server.port}',
    );
    await tap(tester, find.text('Use server password'));
    await tester.enterText(field('Server password'), password);
    await tap(tester, find.text('Connect'));
    await tester.untilShown('Send your password unencrypted?');
    await tap(tester, find.text('Cancel'));
    expect(server.clients, isEmpty);
    expect(values.of(Setting.servers).value, isEmpty);

    await tap(tester, find.text('Connect'));
    await tap(tester, find.text('Send unencrypted'));
    await tester.until(
      () =>
          server.clients.lastOrNull?.heard.any(
            (line) => line.startsWith('PASS') && line.contains(password),
          ) ??
          false,
    );
    await tester.leave();
    expect(folders.values.readAsStringSync(), isNot(contains(password)));
    expect(
      utf8.decode(folders.secretNames.readAsBytesSync()),
      isNot(contains(password)),
    );
  });

  testWidgets('a password that cannot be saved keeps the form open', (
    tester,
  ) async {
    final keyStore = LockableKeyStore();
    FlutterSecureStoragePlatform.instance = keyStore;
    final values = await openForm(tester, newFolders());
    await tester.enterText(field('Server Host'), 'localhost');
    await tap(tester, find.text('Login to an account'));
    await tester.enterText(field('Password'), 'open sesame');
    keyStore.isLocked = true;
    await tap(tester, find.text('Connect'));
    await tester.untilShown('Could not save your password. Try again');
    expect(values.of(Setting.servers).value, isEmpty);
    keyStore.isLocked = false;
    await tap(tester, find.text('Connect'));
    await tester.until(() => values.of(Setting.servers).value.isNotEmpty);
    final id = values.of(Setting.servers).value.single;
    final account = values.of(Setting.account, server: id).value;
    expect(account, values.of(Setting.nick, server: id).value);
    await tester.leave();
  });

  testWidgets('no password stays for a server that was never saved', (
    tester,
  ) async {
    final keyStore = LockableKeyStore()..refused = .serverPassword;
    FlutterSecureStoragePlatform.instance = keyStore;
    final folders = newFolders();
    final values = await openForm(tester, folders);
    await tester.enterText(field('Server Host'), 'localhost');
    await tap(tester, find.text('Login to an account'));
    await tester.enterText(field('Password'), 'open sesame');
    await tap(tester, find.text('Use server password'));
    await tester.enterText(field('Server password'), 'kettle');
    await tap(tester, find.text('Connect'));
    await tester.untilShown('Could not save your password. Try again');
    expect(values.of(Setting.servers).value, isEmpty);
    expect(await keyStore.readAll(options: const {}), isEmpty);
    await tester.leave();
  });
}
