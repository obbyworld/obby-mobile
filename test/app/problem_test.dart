import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';
import 'saved_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Future<AppFolders> phoneOn(
    int port, {
    bool isSecure = false,
    String acceptedCertificate = '',
    String chat = '',
  }) async {
    final folders = newFolders();
    await saveValues(folders, (values) {
      saveServer(values, 'one', port: port, isSecure: isSecure);
      values.of(Setting.acceptedCertificate, server: 'one').value =
          acceptedCertificate;
      values.of(Setting.openChat, server: 'one').value = chat;
      values.of(Setting.openServer).value = 'one';
    });
    return folders;
  }

  bool isRegistered(ScriptedServer server) =>
      server.clients.any((client) => client.heard.contains('NICK maya'));

  testWidgets('an unknown certificate hears nothing before we trust it', (
    tester,
  ) async {
    final server = await ScriptedServer.start(identity: newIdentity());
    await tester.open(await phoneOn(server.port, isSecure: true));
    await tester.untilShown('Unknown certificate. Check it before you connect');
    await tester.tap(find.text('Check the certificate'));
    await tester.untilShown('Trust this certificate');
    expect(
      find.textContaining(RegExp(r'^([0-9A-F]{2}:\u200b){31}[0-9A-F]{2}$')),
      findsOneWidget,
    );
    expect(find.textContaining('localhost'), findsWidgets);
    expect(isRegistered(server), isFalse);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('Trust this certificate'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Trust this certificate'));
    await tester.until(() => isRegistered(server));
    await tester.until(
      () => find.textContaining('Unknown certificate').evaluate().isEmpty,
    );
    await tester.leave();
  });

  testWidgets(
    'a phone says it above the chat, where the list is out of sight',
    (tester) async {
      const phone = Size(400, 800);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = phone;
      await tester.binding.setSurfaceSize(phone);
      addTearDown(() {
        tester.view.reset();
        return tester.binding.setSurfaceSize(null);
      });
      final server = await ScriptedServer.start(identity: newIdentity());
      await tester.open(
        await phoneOn(server.port, isSecure: true, chat: '#tea'),
      );
      final back = find.byType(BackButton).hitTestable();
      await tester.until(() => back.evaluate().isNotEmpty);
      final strip = find.text('Check the certificate').hitTestable();
      await tester.until(() => strip.evaluate().isNotEmpty);
      await tester.leave();
    },
  );

  testWidgets('another certificate than the trusted one says so', (
    tester,
  ) async {
    final server = await ScriptedServer.start(identity: newIdentity());
    await tester.open(
      await phoneOn(
        server.port,
        isSecure: true,
        acceptedCertificate: 'localhost:${server.port} aa',
      ),
    );
    await tester.untilShown(
      'The server shows another certificate. Check it before you connect',
    );
    expect(isRegistered(server), isFalse);
    await tester.leave();
  });

  testWidgets('a lost connection shows after a while, until we are back', (
    tester,
  ) async {
    const lost = 'Connection lost. Reconnect to keep chatting';
    var server = await ScriptedServer.start(stopsWithTest: false);
    final port = server.port;
    await tester.open(await phoneOn(port));
    await tester.until(() => isRegistered(server));
    await server.stop();
    await tester.until(
      () => find.byIcon(Icons.cloud_off_rounded).evaluate().isNotEmpty,
    );
    expect(find.text(lost), findsNothing);
    await tester.untilShown(lost);
    server = await ScriptedServer.start(port: port);
    await tester.tap(find.text('Reconnect'));
    await tester.until(() => isRegistered(server));
    await tester.until(() => find.text(lost).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a hidden problem stays away for the same outage', (
    tester,
  ) async {
    const lost = 'Connection lost. Reconnect to keep chatting';
    final server = await ScriptedServer.start(stopsWithTest: false);
    await server.stop();
    await tester.open(await phoneOn(server.port));
    await tester.untilShown(lost);
    await tester.tap(find.byTooltip('Close'));
    await tester.until(() => find.text(lost).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text(lost), findsNothing);
    await tester.leave();
  });
}
