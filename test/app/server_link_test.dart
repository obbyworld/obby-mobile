import 'dart:async';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/servers/server_form.dart';
import 'package:obby_mobile/features/settings/settings_page.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';
import 'saved_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  String fieldText(WidgetTester tester, String label) => tester
      .widget<TextFormField>(find.widgetWithText(TextFormField, label))
      .controller!
      .text;

  WidgetPredicate isFieldOf(TextEditingController text) =>
      (widget) => widget is TextField && widget.controller == text;

  testWidgets('a link that starts the app fills in the form', (tester) async {
    final values = await tester.open(
      newFolders(),
      links: Stream.value('irc://maya:secret@irc.example.org/#tea,#design'),
    );
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    expect(fieldText(tester, 'Server Host'), 'irc.example.org');
    expect(fieldText(tester, 'Port'), '6697');
    expect(fieldText(tester, 'Nickname'), 'maya');
    expect(find.textContaining('secret'), findsNothing);
    expect(
      find.textContaining('The password in the link was left out'),
      findsOneWidget,
    );
    expect(find.textContaining('Not encrypted.'), findsNothing);
    expect(values.of(Setting.servers).value, isEmpty);

    await tester.tapText('#design');
    await tester.tapText('Connect', of: FilledButton);
    await tester.until(() => values.of(Setting.servers).value.isNotEmpty);
    final server = values.of(Setting.servers).value.single;
    expect(values.of(Setting.isSecure, server: server).value, isTrue);
    expect(values.of(Setting.joinedChannels, server: server).value, ['#tea']);
    expect(values.of(Setting.openChat, server: server).value, '#tea');
    await tester.leave();
  });

  testWidgets('a newer link takes the place of the one before', (tester) async {
    final links = StreamController<String>();
    await tester.open(newFolders(), links: links.stream);
    links.add('ircs://one.example.org');
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    links
      ..add('https://three.example.org')
      ..add('ircs://two.example.org');
    await tester.until(
      () =>
          find.byType(ServerForm).evaluate().length == 1 &&
          fieldText(tester, 'Server Host') == 'two.example.org',
    );
    await tester.leave();
  });

  testWidgets('a link closes what covers the whole screen', (tester) async {
    final links = StreamController<String>();
    await tester.open(newFolders(), links: links.stream);
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const Text('a picture')));
    await tester.until(() => find.text('a picture').evaluate().isNotEmpty);
    links.add('ircs://one.example.org');
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    await tester.until(() => find.text('a picture').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a link closes a menu and leaves a form with text in it', (
    tester,
  ) async {
    final links = StreamController<String>();
    await tester.open(newFolders(), links: links.stream);
    final text = TextEditingController(text: '');
    void show() => unawaited(
      showObbySheet<void>(
        tester.element(find.byType(AppShell)),
        child: TextField(controller: text),
      ),
    );
    show();
    await tester.until(() => find.byType(TextField).evaluate().isNotEmpty);
    links.add('ircs://one.example.org');
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    await tester.until(
      () => find.byWidgetPredicate(isFieldOf(text)).evaluate().isEmpty,
    );

    text.text = 'half a reason';
    show();
    await tester.until(
      () => find.byWidgetPredicate(isFieldOf(text)).evaluate().isNotEmpty,
    );
    links.add('ircs://two.example.org');
    await tester.untilShown('two.example.org');
    expect(find.byWidgetPredicate(isFieldOf(text)), findsOneWidget);
    await tester.leave();
  });

  testWidgets('a newer link also takes the place of an open question', (
    tester,
  ) async {
    final links = StreamController<String>();
    await tester.open(newFolders(), links: links.stream);
    links.add('irc://one.example.org:7000');
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    await tester.tapText('Encrypt the connection');
    await tester.tapText('Use server password');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Server password'),
      'sesame',
    );
    await tester.tapText('Connect', of: FilledButton);
    await tester.untilShown('Send your password unencrypted?');
    links.add('ircs://two.example.org');
    await tester.until(
      () =>
          find.byType(ServerForm).evaluate().length == 1 &&
          fieldText(tester, 'Server Host') == 'two.example.org',
    );
    expect(find.byType(AlertDialog), findsNothing);
    await tester.leave();
  });

  testWidgets('a saved channel opens at once, also while we are away', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final values = await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.isEnabled, server: 'one').value = false,
      ),
      links: Stream.value('irc://localhost:${server.port}/#Tea'),
    );
    await tester.until(
      () => values.of(Setting.openChat, server: 'one').value.isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(FilledButton, 'Join'), findsNothing);
    expect(server.clients, isEmpty);
    await tester.leave();
  });

  testWidgets('a channel on a server we have opens once we agree to join', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final links = StreamController<String>();
    final values = await tester.open(
      await phoneOn(server.port),
      links: links.stream,
    );
    await tester.until(() => hasJoined(server, '#tea'));

    links.add('irc://localhost:${server.port}/#design');
    await tester.untilShown('#design');
    await tester.pump(const Duration(milliseconds: 400));
    expect(hasJoined(server, '#design'), isFalse);
    expect(find.byType(ServerForm), findsNothing);
    await tester.tapText('Join', of: FilledButton);
    await tester.until(() => hasJoined(server, '#design'));
    expect(values.of(Setting.openChat, server: 'one').value, '#design');

    unawaited(tester.element(find.byType(AppShell)).push('/settings'));
    await tester.until(() => find.byType(SettingsPage).evaluate().isNotEmpty);
    links.add('irc://localhost:${server.port}/#tea');
    await tester.until(
      () => values.of(Setting.openChat, server: 'one').value == '#tea',
    );
    await tester.until(() => find.byType(SettingsPage).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a link never connects a server that we turned off', (
    tester,
  ) async {
    final server = await ScriptedServer.start();
    final links = StreamController<String>();
    await tester.open(
      await phoneOn(
        server.port,
        channels: [],
        change: (values) =>
            values.of(Setting.isEnabled, server: 'one').value = false,
      ),
      links: links.stream,
    );
    links.add('irc://localhost:${server.port}/#design');
    await tester.untilShown('#design');
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.clients, isEmpty);

    await tester.tapText('Join', of: FilledButton);
    await tester.until(() => hasJoined(server, '#design'));
    await tester.leave();
  });

  testWidgets('a saved login stays with its own port', (tester) async {
    final server = await ScriptedServer.start();
    await tester.open(
      await phoneOn(server.port),
      links: Stream.value('ircs://localhost:${server.port + 1}/#tea'),
    );
    await tester.until(() => find.byType(ServerForm).evaluate().isNotEmpty);
    expect(fieldText(tester, 'Port'), '${server.port + 1}');
    await tester.leave();
  });
}
