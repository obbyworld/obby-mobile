import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/join_channel.dart';
import 'package:obby_mobile/app/shell/server_chats.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';
import 'saved_app.dart';

/// A server with accounts. The password of everybody is `hunter2` and every
/// code is `123456`.
final class _Accounts {
  new({this.needsEmail = false, this.asksCode = false});

  final bool needsEmail;
  bool asksCode;

  /// Keeps what it would say to a login for later.
  bool holdsLogins = false;
  VoidCallback? release;

  /// Whom it lets into #vip.
  bool isVip(ScriptedClient client) =>
      client.heard.contains('AUTHENTICATE PLAIN');
  bool isOpen = true;

  String get offers => [
    'sasl=PLAIN,TOTP',
    'draft/account-registration${needsEmail ? '=email-required' : ''}',
    'draft/account-recovery',
    'draft/account-2fa=totp',
  ].join(' ');

  final _hasPassword = Expando<bool>();
  final _passwords = <String>{'hunter2'};
  var _credentials = <String>[];

  bool answer(ScriptedClient client, String line) {
    final [head, ...last] = line.split(' :');
    final reply = switch ([
      ...head.split(' '),
      if (last.isNotEmpty) last.join(' :'),
    ]) {
      ['REGISTER', _, '*', _] when needsEmail =>
        'FAIL REGISTER BAD_EMAIL * :Give an address',
      ['REGISTER', _, '*@', _] => 'FAIL REGISTER BAD_EMAIL *@ :No such address',
      ['REGISTER', final account, _, final password] => _register(
        account,
        password,
      ),
      ['VERIFY', final account, '123456'] => 'VERIFY SUCCESS $account :Welcome',
      ['VERIFY', final account, _] =>
        'FAIL VERIFY BAD_CODE $account :Wrong code',
      ['RECOVER', 'REQUEST', final account] =>
        'NOTE RECOVER CODE_SENT $account :Look at your mail',
      ['RECOVER', 'CONFIRM', final account, '123456'] =>
        'NOTE RECOVER VERIFIED $account :Right',
      ['SETPASS', final password] => _setPassword(password),
      ['AUTHENTICATE', 'PLAIN' || 'TOTP'] => 'AUTHENTICATE +',
      ['AUTHENTICATE', final answer] => _logIn(
        client,
        utf8.decode(base64.decode(answer)),
      ),
      ['2FA', 'STATUS'] => 'NOTE 2FA ${asksCode ? 'ENABLED' : 'DISABLED'} :.',
      ['2FA', 'LIST'] when _credentials.isEmpty => 'NOTE 2FA NO_CREDENTIALS :.',
      ['2FA', 'LIST'] => _credentials.join('\r\n:irc.test '),
      ['2FA', 'CHALLENGE', 'totp'] =>
        'NOTE 2FA REGISTRATION_CHALLENGE totp '
            '${base64.encode(utf8.encode('{"secret":"JBSWY3DP"}'))}',
      ['2FA', 'ADD', 'totp', final name, '123456'] => _addApp(name),
      ['2FA', 'ENABLE'] => _setCode(asks: true),
      ['2FA', 'DISABLE', 'totp', '123456'] => _setCode(asks: false),
      ['2FA', 'DISABLE', ...] => 'FAIL 2FA INVALID_CODE :Wrong code',
      ['JOIN', '#vip'] when !isOpen || !isVip(client) =>
        '477 maya #vip :Only for our members',
      _ => null,
    };
    if (reply == null) return false;
    void say() => client.say(':irc.test $reply');
    if (holdsLogins && reply.contains(' 903 ')) {
      release = say;
      return true;
    }
    say();
    return true;
  }

  String _register(String account, String password) {
    _passwords.add(password);
    return needsEmail
        ? 'REGISTER VERIFICATION_REQUIRED $account :Look at your mail'
        : 'REGISTER SUCCESS $account :Welcome';
  }

  String _setPassword(String password) {
    _passwords
      ..clear()
      ..add(password);
    return 'NOTE SETPASS SUCCESS maya :Changed';
  }

  String _logIn(ScriptedClient client, String answer) {
    final isRight = _hasPassword[client] ?? false
        ? answer == '123456'
        : _passwords.contains(answer.split('\u0000').last);
    if (!isRight) return '904 maya :No';
    if (asksCode && _hasPassword[client] == null) {
      _hasPassword[client] = true;
      return 'AUTHENTICATE 2FA-REQUIRED';
    }
    return '900 maya maya!u@h maya :Logged in\r\n:irc.test 903 maya :Fine';
  }

  String _addApp(String name) {
    _credentials = ['NOTE 2FA CREDENTIAL 7 totp $name 2026-01-02 :.'];
    return '2FA ADD SUCCESS totp 7 :Added';
  }

  String _setCode({required bool asks}) {
    asksCode = asks;
    return '2FA ${asks ? 'ENABLE' : 'DISABLE'} SUCCESS :.';
  }
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  Future<void> trust(WidgetTester tester) async {
    await tester.tapText('Check the certificate');
    await tester.tapText('Trust this certificate');
  }

  Future<(ScriptedServer, ValueStore)> start(
    WidgetTester tester,
    _Accounts accounts, {
    String account = '',
    bool isSecure = true,
    List<String> channels = const [],
  }) async {
    final server = await ScriptedServer.start(
      identity: isSecure ? newIdentity() : null,
      offers: accounts.offers,
      answer: accounts.answer,
    );
    final folders = newFolders();
    await saveValues(folders, (values) {
      saveServer(
        values,
        'one',
        port: server.port,
        isSecure: isSecure,
        channels: channels,
      );
      values.of(Setting.openServer).value = 'one';
      values.of(Setting.account, server: 'one').value = account;
    });
    final values = await tester.open(folders);
    if (isSecure && account.isEmpty) await trust(tester);
    return (server, values);
  }

  Future<void> write(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), text);
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Logs in to the account maya from the strip.
  Future<void> logIn(WidgetTester tester, String password) async {
    await write(tester, 'Password', password);
    await tester.tapText('Log in', of: FilledButton);
  }

  Future<void> openOwnMenu(WidgetTester tester, String entry) async {
    await tester.tap(find.text('maya').last);
    await tester.untilShown('Copy nickname');
    await tester.tapText(entry);
  }

  String accountOf(ValueStore values) =>
      values.of(Setting.account, server: 'one').value;

  bool isLoggedIn(WidgetTester tester) {
    final app = tester.state<ObbyAppState>(find.byType(ObbyApp));
    final session = app.startup!.connections!['one'];
    return session?.state.value.me.account == 'maya';
  }

  Session sessionOf(WidgetTester tester) => tester
      .state<ObbyAppState>(find.byType(ObbyApp))
      .startup!
      .connections!['one']!;

  ShellState shellOf(WidgetTester tester) =>
      tester.widget<ServerChats>(find.byType(ServerChats)).shell;

  testWidgets('a guest registers their nick and is logged in with it', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts());
    await tester.untilShown('maya is not registered. Register it to keep it');
    await tester.tapText('Register');
    await write(tester, 'Password', 'correct horse');
    await tester.tapText('Register', of: FilledButton);
    await tester.until(() => accountOf(values) == 'maya');
    await tester.until(
      () => server.clients.last.heard.contains('AUTHENTICATE PLAIN'),
    );
    await tester.until(
      () => find.textContaining('not registered').evaluate().isEmpty,
    );
    await tester.leave();
  });

  testWidgets('the emailed code still works after the server hung up', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts(needsEmail: true));
    await tester.untilShown('maya is not registered. Register it to keep it');
    await tester.tapText('Register');
    await write(tester, 'Email', 'maya');
    await write(tester, 'Password', 'correct horse');
    await tester.tapText('Register', of: FilledButton);
    await tester.untilShown('Enter a valid email address');
    await write(tester, 'Email', 'maya@example.org');
    await tester.tapText('Register', of: FilledButton);
    await tester.untilShown('Enter the code sent to your email');
    await server.clients.last.hangUp();
    await write(tester, 'Code', '999999');
    await tester.tapText('Verify');
    await tester.untilShown('Check the code and try again');
    await write(tester, 'Code', '123456');
    await tester.tapText('Verify');
    await tester.until(() => accountOf(values) == 'maya');
    expect(values.of(Setting.unverifiedAccount, server: 'one').value, isEmpty);
    await tester.leave();
  });

  testWidgets('a wrong password says so and lets us try again', (tester) async {
    final (server, values) = await start(tester, _Accounts());
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'wrong');
    await tester.untilShown(
      'Sign-in failed. Check the account name and password',
    );
    await logIn(tester, 'hunter2');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    expect(accountOf(values), 'maya');
    expect(server.clients.last.heard, contains('AUTHENTICATE PLAIN'));
    await tester.leave();
  });

  testWidgets('a lost password asks for it again, or goes on as a guest', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts(), account: 'maya');
    await tester.untilShown('Your saved password is gone. Log in again');
    expect(server.clients, isEmpty);
    await tester.tapText('Log in');
    await tester.tapText('Go on as a guest');
    await trust(tester);
    await tester.until(() => server.clients.isNotEmpty);
    expect(accountOf(values), isEmpty);
    await tester.untilShown('maya is not registered. Register it to keep it');
    await tester.leave();
  });

  testWidgets('a login that needs a code asks until the code is right', (
    tester,
  ) async {
    await start(tester, _Accounts(asksCode: true));
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'hunter2');
    await tester.untilShown('Verify');
    await write(tester, 'Code', '000000');
    await tester.tapText('Verify');
    await tester.untilShown('Check the code and try again');
    await tester.until(
      () =>
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Verify'))
              .onPressed !=
          null,
    );
    await write(tester, 'Code', '123456');
    await tester.tapText('Verify');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a forgotten password is set anew and logs us in', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts());
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'forgotten');
    await tester.untilShown(
      'Sign-in failed. Check the account name and password',
    );
    await tester.tapText('Forgot password?');
    await tester.tapText('Send code');
    await tester.untilShown('Enter the code sent to your email');
    await write(tester, 'Code', '123456');
    await tester.tapText('Verify');
    await tester.untilShown('Set new password');
    await write(tester, 'New password', 'correct');
    await write(tester, 'Confirm new password', 'other');
    await tester.tapText('Set new password');
    await tester.untilShown("Passwords don't match.");
    await write(tester, 'Confirm new password', 'correct');
    await tester.tapText('Set new password');
    await tester.until(() => isLoggedIn(tester));
    expect(accountOf(values), 'maya');
    expect(server.clients.last.heard, contains('AUTHENTICATE PLAIN'));
    await openOwnMenu(tester, 'Change password');
    await tester.leave();
  });

  testWidgets('an authenticator app is added, asked for and turned off', (
    tester,
  ) async {
    final accounts = _Accounts();
    await start(tester, accounts);
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'hunter2');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await openOwnMenu(tester, 'Two-factor authentication');
    await tester.untilShown(
      'Add an authenticator app to ask for a code at every login',
    );
    await tester.tapText('Add authenticator app');
    await tester.untilShown('JBSWY3DP');
    final copied = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('world.obby.mobile/privacy'),
      (call) async => copied.add(call),
    );
    await tester.tap(find.byTooltip('Copy'));
    await tester.until(() => copied.isNotEmpty);
    expect(copied.single.method, 'copyPrivately');
    expect(copied.single.arguments, 'JBSWY3DP');
    await write(tester, 'Name, without spaces', 'phone');
    await write(tester, 'Code', '123456');
    await tester.tapText('Verify');
    await tester.untilShown('phone');
    await tester.tapText('Ask for a code at every login');
    await tester.until(() => accounts.asksCode);
    await tester.untilShown(
      'Add another one or disable 2FA before you remove the last one',
    );
    await tester.tapText('Ask for a code at every login');
    await write(tester, 'Code', '000000');
    await tester.tapText('Disable 2FA');
    await tester.untilShown('Check the code and try again');
    await write(tester, 'Code', '123456');
    await tester.tapText('Disable 2FA');
    await tester.until(() => !accounts.asksCode);
    await tester.leave();
  });

  testWidgets('another account asks whether the saved chats go along', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts());
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'hunter2');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    server.clients.last.say(':bob!u@h PRIVMSG maya :the kettle is on');
    await tester.untilShown('bob');
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await tester.until(
      () => startup.news.values.single.unread.value.isNotEmpty,
    );

    await openOwnMenu(tester, 'Log in to another account');
    await write(tester, 'Account name', 'mia');
    await logIn(tester, 'hunter2');
    await tester.untilShown('Move your saved chats?');
    await tester.tapText('Move');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    expect(accountOf(values), 'mia');
    expect(
      await hasHistory(networkOf(values, 'one'), startup.history!),
      isTrue,
    );
    await tester.leave();
  });

  testWidgets('a password leaves unencrypted only after we agreed', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts(), isSecure: false);
    bool hasSent() => server.clients.any(
      (client) => client.heard.any((line) => line.startsWith('AUTHENTICATE')),
    );
    await tester.untilShown('Online');
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'hunter2');
    await tester.untilShown('Send your password unencrypted?');
    await tester.tapText('Cancel');
    await tester.pump(const Duration(milliseconds: 500));
    expect(accountOf(values), isEmpty);
    expect(hasSent(), isFalse);
    await tester.tapText('Log in', of: FilledButton);
    await tester.tapText('Send unencrypted');
    await tester.until(hasSent);
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a password is not registered over an open link', (tester) async {
    final (server, _) = await start(tester, _Accounts(), isSecure: false);
    await tester.tapText('Register');
    await write(tester, 'Password', 'correct');
    await tester.tapText('Register', of: FilledButton);
    await tester.untilShown(
      'Not sent, since others on the way could read it. '
      'Encrypt the connection first',
    );
    expect(
      server.clients.last.heard.where((line) => line.contains('correct')),
      isEmpty,
    );
    await tester.leave();
  });

  /// Everything the server heard from clients that never logged in.
  Iterable<String> heardFromGuests(ScriptedServer server) => server.clients
      .where((client) => !client.heard.contains('AUTHENTICATE PLAIN'))
      .expand((client) => client.heard);

  testWidgets('a forgotten password never brings a guest into the channels', (
    tester,
  ) async {
    final (server, values) = await start(
      tester,
      _Accounts(),
      account: 'maya',
      channels: ['#tea', '#secret-club'],
    );
    await tester.untilShown('Your saved password is gone. Log in again');
    await tester.tapText('Log in');
    await tester.tapText('Forgot password?');
    await tester.untilShown('Send code');
    expect(accountOf(values), 'maya');
    await tester.tapText('Send code');
    await trust(tester);
    await tester.tapText('Log in');
    await tester.tapText('Forgot password?');
    await tester.tapText('Send code');
    await tester.untilShown('Enter the code sent to your email');
    expect(accountOf(values), 'maya');
    expect(
      heardFromGuests(server),
      allOf(
        contains('RECOVER REQUEST maya'),
        isNot(contains(startsWith('JOIN'))),
      ),
    );
    await tester.binding.handlePopRoute();
    await tester.untilShown('Your saved password is gone. Log in again');
    expect(accountOf(values), 'maya');
    await tester.pump(const Duration(seconds: 1));
    expect(heardFromGuests(server), isNot(contains(startsWith('JOIN'))));
    await tester.leave();
  });

  testWidgets('the login that works stays until the server takes another', (
    tester,
  ) async {
    final (server, values) = await start(tester, _Accounts());
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'hunter2');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.until(() => isLoggedIn(tester));

    await openOwnMenu(tester, 'Log in to another account');
    await write(tester, 'Account name', 'other');
    await logIn(tester, 'wrong');
    await tester.untilShown(
      'Sign-in failed. Check the account name and password',
    );
    expect(accountOf(values), 'maya');
    final clients = server.clients.length;
    await tester.binding.handlePopRoute();
    await tester.until(() => server.clients.length > clients);
    await tester.until(() => isLoggedIn(tester));
    expect(accountOf(values), 'maya');
    await tester.leave();
  });

  testWidgets('a guest whose login failed stays away until they choose', (
    tester,
  ) async {
    final (server, values) = await start(
      tester,
      _Accounts(),
      channels: ['#tea'],
    );
    await tester.until(() => hasJoined(server, '#tea'));
    await openOwnMenu(tester, 'Log in');
    await logIn(tester, 'wrong');
    await tester.untilShown(
      'Sign-in failed. Check the account name and password',
    );
    final clients = server.clients.length;
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 2));
    expect(server.clients, hasLength(clients));
    await tester.tapText('Log in again');
    await tester.tapText('Go on as a guest');
    await tester.until(() => server.clients.length > clients);
    await tester.until(() => hasJoined(server, '#tea'));
    expect(accountOf(values), isEmpty);
    await tester.leave();
  });

  testWidgets('the welcome of a guest does not end a login', (tester) async {
    final (server, _) = await start(tester, _Accounts());
    await tester.until(() => server.clients.isNotEmpty);
    await openOwnMenu(tester, 'Log in');
    await tester.untilShown('Forgot password?');
    // The guest connects again while the reader types.
    final clients = server.clients.length;
    sessionOf(tester).connect();
    await write(tester, 'Password', 'hunter2');
    await tester.until(() => server.clients.length > clients);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.until(() => isLoggedIn(tester));
    await tester.leave();
  });

  testWidgets('a login that comes through while its sheet closes changes no '
      'page', (tester) async {
    final accounts = _Accounts();
    final (_, values) = await start(tester, accounts);
    await openOwnMenu(tester, 'Log in');
    accounts.holdsLogins = true;
    await logIn(tester, 'hunter2');
    await tester.until(() => accounts.release != null);
    await tester.binding.handlePopRoute();
    await tester.pump();
    accounts.release!();
    await tester.until(() => accountOf(values) == 'maya');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    expect(find.byType(NetworkHeader), findsOneWidget);
    await tester.leave();
  });

  testWidgets('a channel for members opens after the login, or says why not', (
    tester,
  ) async {
    final accounts = _Accounts();
    final (server, _) = await start(tester, accounts);
    await tester.until(() => sessionOf(tester).state.value.me.nick == 'maya');
    openChannel(shellOf(tester), sessionOf(tester), '#vip');
    await tester.untilShown('Log in to join this channel');
    await tester.tap(find.text('Log in').last);
    await tester.until(() => find.byType(TextFormField).evaluate().isNotEmpty);
    await logIn(tester, 'hunter2');
    await tester.until(() => isLoggedIn(tester));
    await tester.until(() => hasJoined(server, '#vip'));
    await tester.until(
      () => find.text('Log in to join this channel').evaluate().isEmpty,
    );

    accounts.isOpen = false;
    sessionOf(tester).send(const CommandPart(channel: '#vip'));
    server.clients.last.say(':maya!u@h PART #vip');
    await tester.until(() => !isJoined(sessionOf(tester), '#vip'));
    openChannel(shellOf(tester), sessionOf(tester), '#vip');
    await tester.untilShown('The server refused: Only for our members');
    accounts.isOpen = true;
    await tester.tapText('Try again');
    await tester.until(() => find.text('Try again').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('a password that cannot be saved says so', (tester) async {
    final (_, values) = await start(tester, _Accounts());
    final store = FlutterSecureStoragePlatform.instance as LockableKeyStore;
    await openOwnMenu(tester, 'Log in');
    store.isLocked = true;
    await logIn(tester, 'hunter2');
    await tester.until(() => find.byType(TextFormField).evaluate().isEmpty);
    await tester.untilShown(
      'Your password could not be saved. You will need it again next time',
    );
    expect(accountOf(values), 'maya');

    // It is the only copy, so another form leaves it alone.
    await openOwnMenu(tester, 'Change password');
    await tester.untilShown('New password');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(isLoggedIn(tester), isTrue);
    store.isLocked = false;
    await tester.tapText('Try again');
    await tester.until(() => find.text('Try again').evaluate().isEmpty);
    await tester.leave();
  });

  testWidgets('the emailed code can be entered after going back', (
    tester,
  ) async {
    final (_, values) = await start(tester, _Accounts(needsEmail: true));
    await tester.untilShown('maya is not registered. Register it to keep it');
    await tester.tapText('Register');
    await write(tester, 'Email', 'maya@example.org');
    await write(tester, 'Password', 'correct horse');
    await tester.tapText('Register', of: FilledButton);
    await tester.untilShown('Enter the code sent to your email');
    await tester.tapText('Back');
    await tester.untilShown('Email');
    // The server refuses this one, so the first password stays the right one.
    await write(tester, 'Email', '*@');
    await write(tester, 'Password', 'other');
    await tester.tapText('Register', of: FilledButton);
    await tester.untilShown('Enter a valid email address');
    await tester.tapText('Enter code');
    await write(tester, 'Code', '123456');
    await tester.tapText('Verify');
    await tester.until(() => isLoggedIn(tester));
    expect(accountOf(values), 'maya');
    await tester.leave();
  });
}
