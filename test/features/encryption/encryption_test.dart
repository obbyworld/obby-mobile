import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/features/encryption/encryption_actions.dart';
import 'package:obby_mobile/features/encryption/encryption_lock.dart';
import 'package:obby_mobile/features/encryption/encryption_sheet.dart';
import 'package:obby_mobile/features/encryption/encryption_strip.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import 'encryption_states.dart';

Matcher _asks(EncryptionAction action) =>
    equals([CommandEncryption(nick: 'iris', action: action)]);

void main() {
  late List<Command> sent;
  setUp(() => sent = []);

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: obbyTheme(Brightness.dark),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  EncryptionStrip strip(
    EncryptionState state, {
    KeysStatus keys = KeysStatus.ready,
    VoidCallback? onVerify,
    VoidCallback? onTryAgain,
    VoidCallback? onGiveUp,
  }) => EncryptionStrip(
    state,
    keys: keys,
    nick: 'iris',
    theirNumber: theirNumber,
    send: sent.add,
    onVerify: onVerify ?? () => fail('nobody asked for it'),
    onTryAgain: onTryAgain,
    onGiveUp: onGiveUp,
  );

  EncryptionDetails details(EncryptionState state, {bool isOnline = true}) =>
      EncryptionDetails(
        state,
        keys: KeysStatus.ready,
        nick: 'iris',
        theirNumber: theirNumber,
        ourNumber: ourNumber,
        send: isOnline ? sent.add : null,
      );

  List<String> buttons(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.bySubtype<ButtonStyleButton>(),
        matching: find.byType(Text),
      ),
    ))
      text.data!,
  ];

  testWidgets('each state has a shape and a spoken name of its own', (
    tester,
  ) async {
    final icons = <IconData?>{};
    final names = <String?>{};
    for (final keys in [KeysStatus.ready, KeysStatus.lost]) {
      for (final state in encryptionStates.values) {
        await show(
          tester,
          EncryptionLock(state, keys: keys, nick: 'iris', onPressed: () {}),
        );
        icons.add(tester.widget<Icon>(find.byType(Icon)).icon);
        names.add(tester.widget<IconButton>(find.byType(IconButton)).tooltip);
      }
    }
    expect(icons, hasLength(encryptionStates.length + 1));
    expect(names, hasLength(encryptionStates.length + 1));
  });

  testWidgets('the strip is there only for a decision', (tester) async {
    final offered = <String, List<String>>{};
    for (final MapEntry(key: name, value: state) in encryptionStates.entries) {
      await show(tester, strip(state));
      offered[name] = buttons(tester);
    }
    expect(offered, {
      'none': <String>[],
      'negotiating': ['Cancel encryption'],
      'offered': ['Accept', 'Decline'],
      'unverified': <String>[],
      'verified': <String>[],
      'closed': ['Encrypt this chat', 'End encryption'],
      'changed': ['Verify…'],
      'stopped': ['Encrypt this chat', 'End encryption'],
    });
  });

  testWidgets('an offer is taken with the key on the screen', (tester) async {
    await show(tester, strip(const EncryptionStateOfferReceived()));
    await tester.tap(find.text('Accept'));
    expect(
      sent,
      _asks(const EncryptionActionAccept(safetyNumber: theirNumber)),
    );
    sent.clear();
    await tester.tap(find.text('Decline'));
    expect(sent, _asks(const EncryptionActionReject()));
  });

  testWidgets('only a second tap makes a chat plain', (tester) async {
    for (final (state, label) in [
      (encryptionStates['stopped']!, 'End encryption'),
      (encryptionStates['closed']!, 'End encryption'),
      (encryptionStates['negotiating']!, 'Cancel encryption'),
    ]) {
      await show(tester, strip(state));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('End encryption?'), findsOneWidget);
      expect(sent, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End encryption').last);
      await tester.pumpAndSettle();
      expect(sent, _asks(const EncryptionActionEnd()));
      sent.clear();
    }
  });

  testWidgets('new keys are made once the reader knows what follows', (
    tester,
  ) async {
    for (final keys in [KeysStatus.lost, KeysStatus.damaged]) {
      sent.clear();
      await show(tester, strip(const EncryptionStateNone(), keys: keys));
      await tester.tap(find.text('Make new keys'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.text('Make new keys').last);
      await tester.pumpAndSettle();
      expect(sent, [const CommandResetEncryptionIdentity()]);
    }
  });

  testWidgets('trouble with our own keys comes before the chat', (
    tester,
  ) async {
    for (final keys in KeysStatus.values) {
      await show(
        tester,
        strip(const EncryptionStateOfferReceived(), keys: keys),
      );
      expect(
        find.text('Accept'),
        isBlockedBy(keys) ? findsNothing : findsOneWidget,
        reason: keys.name,
      );
    }
  });

  testWidgets(
    'a decision comes before what the disk or the key store refused',
    (tester) async {
      final asked = <String>[];
      await show(
        tester,
        strip(
          const EncryptionStateOfferReceived(),
          keys: .notSaved,
          onTryAgain: () => asked.add('again'),
          onGiveUp: () => asked.add('give up'),
        ),
      );
      expect(buttons(tester), ['Accept', 'Decline', 'Try again']);
      await tester.tap(find.text('Try again'));
      await tester.tap(find.byTooltip('Close'));
      expect(asked, ['again', 'give up']);

      await show(
        tester,
        strip(const EncryptionStateNegotiating(), keys: .notSaved),
      );
      expect(buttons(tester), ['Cancel encryption']);
      expect(find.textContaining('could not be saved yet'), findsOneWidget);
    },
  );

  testWidgets('a press ends when its button changes', (tester) async {
    await show(tester, details(const EncryptionStateNegotiating()));
    final press = await tester.startGesture(
      tester.getCenter(find.text('Cancel encryption')),
    );
    await show(
      tester,
      details(
        const EncryptionStateEstablished(verified: true, peerClosed: false),
      ),
    );
    await press.moveTo(tester.getCenter(find.text('End encryption')));
    await press.up();
    await tester.pumpAndSettle();
    expect(find.text('End encryption?'), findsNothing);
  });

  testWidgets('the sheet turns encryption on, but not without a connection', (
    tester,
  ) async {
    await show(tester, details(const EncryptionStateNone(), isOnline: false));
    await tester.tap(find.text('Encrypt this chat'));
    expect(sent, isEmpty);
    await show(tester, details(const EncryptionStateNone()));
    await tester.tap(find.text('Encrypt this chat'));
    expect(sent, _asks(const EncryptionActionStart()));
  });

  testWidgets('nothing starts where it cannot work', (tester) async {
    for (final reason in EncryptionProblem.values) {
      await show(tester, details(EncryptionStateStopped(reason: reason)));
      expect(buttons(tester), [
        if (!{
          EncryptionProblem.unsupportedServer,
          EncryptionProblem.notSeeded,
          EncryptionProblem.keysUnavailable,
        }.contains(reason))
          'Encrypt this chat',
        'End encryption',
      ], reason: reason.name);
    }
  });

  testWidgets('each decision about a key names the key on the screen', (
    tester,
  ) async {
    for (final (state, label, action) in [
      (
        'unverified',
        'Mark as verified',
        const EncryptionActionMarkVerified(safetyNumber: theirNumber),
      ),
      (
        'changed',
        'Accept new key',
        const EncryptionActionTrustNewKey(safetyNumber: theirNumber),
      ),
      ('changed', 'Keep the old key', const EncryptionActionReject()),
    ]) {
      sent.clear();
      await show(tester, details(encryptionStates[state]!));
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      expect(sent, _asks(action), reason: label);
    }
    await show(tester, details(encryptionStates['verified']!));
    expect(find.text('Mark as verified'), findsNothing);
  });
}
