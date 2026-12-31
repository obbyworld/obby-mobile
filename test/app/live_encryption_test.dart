import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';

import '../engine/engine_fixture.dart';
import '../engine/relay_server.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  late Phone other;

  /// Opens our chat with iris, who sits at another device.
  Future<(ScriptedServer, Session)> open(WidgetTester tester) async {
    final server = await startRelay();
    other = await Phone.start()
      ..addServer('other', port: server.port, nick: 'iris');
    await tester.open(
      await phoneOn(
        server.port,
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = 'iris',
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

  bool wasPlain(ScriptedServer server, String text) => server.clients
      .expand((client) => client.heard)
      .any((line) => line.contains(text));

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
    await tester.tapAt(const Offset(20, 40));
    await tester.pump(const Duration(milliseconds: 500));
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

  testWidgets('we accept the encryption another person offers', (tester) async {
    final (server, iris) = await open(tester);
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionStart()),
    );
    await tester.untilShown(
      '\u2068iris\u2069 wants to start an encrypted chat',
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

  testWidgets('what encryption held back goes out plain only when we say so', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final (server, iris) = await open(tester);
    await tester.tap(lock('Not encrypted'));
    await tester.tapText('Encrypt this chat');
    await tester.draw(
      iris.untilEncryption<EncryptionStateOfferReceived>('maya'),
    );
    iris.send(
      const CommandEncryption(nick: 'maya', action: EncryptionActionReject()),
    );
    await tester.untilShown('\u2068iris\u2069 declined encryption.');
    await tester.tapAt(const Offset(20, 40));
    await tester.pump(const Duration(milliseconds: 500));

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
    expect(find.text('Try again'), findsNWidgets(texts.length));
    expect(find.text('Send unencrypted'), findsNothing);
    expect(wasPlain(server, 'secret'), isFalse);

    await tester.tapText('Cancel encryption');
    await tester.untilShown('End encryption?');
    await tester.tapText('End encryption');
    await untilLock(tester, 'Not encrypted');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Send unencrypted'), findsNWidgets(texts.length));
    expect(wasPlain(server, 'secret'), isFalse);

    await tester.tap(find.text('Send unencrypted').first);
    await tester.until(() => wasPlain(server, 'secret'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Send unencrypted'), findsNWidgets(texts.length - 1));
    await leave(tester);
  });

  testWidgets('a verified person with another key stops the chat until we '
      'decide', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    await untilLock(tester, 'Encrypted & verified');
    await tester.tapAt(const Offset(20, 40));
    await tester.pump(const Duration(milliseconds: 500));

    iris.send(const CommandResetEncryptionIdentity());
    offer();
    await untilLock(tester, 'Encryption key changed');
    final after = (await tester.draw(iris.safetyNumber()))!;
    expect(after, isNot(before));
    await say(tester, 'not for a stranger');
    await tester.untilShown('Try again');
    expect(wasPlain(server, 'stranger'), isFalse);

    await tester.tapText('Verify…');
    await tester.untilShown(inRows(after));
    expect(find.text(inRows(before)), findsOneWidget);
    await tester.tapText('Accept new key');
    await untilLock(tester, 'Encrypted, not verified');
    await leave(tester);
  });
}
