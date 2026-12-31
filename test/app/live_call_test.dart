import 'dart:async';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  final joinButton = find.byTooltip('Join voice channel talk');

  Future<ScriptedServer> open(WidgetTester tester, String caps) async {
    final server = await ScriptedServer.start(
      offers: 'message-tags server-time $caps',
      answer: (client, line) {
        if (!line.startsWith('JOIN')) return false;
        client
          ..say(':irc.test 005 maya CHANTYPES=#^ :are supported')
          ..say(':maya!u@h JOIN ^talk')
          ..say(':irc.test 353 maya = ^talk :maya iris')
          ..say(':irc.test 366 maya ^talk :End');
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        channels: const ['^talk'],
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '^talk',
      ),
    );
    await tester.until(() => hasJoined(server, '^talk'));
    await tester.until(() => find.text('2 people').evaluate().isNotEmpty);
    return server;
  }

  testWidgets('one tap in the header joins, and the bar stays everywhere', (
    tester,
  ) async {
    final server = await open(tester, 'obsidianirc/voice');
    await tester.tap(joinButton);
    await tester.until(() => find.byType(ChatHeader).evaluate().isEmpty);
    expect(find.text('Connecting'), findsOne);
    await tester.until(
      () => server.clients.last.heard.any((line) => line.contains('join')),
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.until(() => find.byType(ChatHeader).evaluate().isNotEmpty);
    await tester.until(
      () => find.byTooltip('Leave call').evaluate().length == 1,
    );
    expect(joinButton, findsNothing);

    await tester.tap(find.text('^talk').first);
    await tester.tap(find.text('^talk').first);
    await tester.until(() => find.byType(ChatHeader).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Back'));
    await tester.until(() => find.byType(ChatHeader).evaluate().isNotEmpty);
    await tester.until(
      () => find.byTooltip('Leave call').evaluate().length == 1,
    );

    final header = tester.element(find.byType(ChatHeader));
    unawaited(header.push('/settings'));
    await tester.untilShown('Search settings');
    await tester.tap(find.byTooltip('Leave call'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Leave call'), findsNothing);
    await tester.leave();
  });

  testWidgets('a server without calls shows no way to join one', (
    tester,
  ) async {
    await open(tester, '');
    expect(joinButton, findsNothing);
    await tester.leave();
  });
}
