import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../../../data/net/sample_files.dart';
import '../../encryption/encryption_states.dart';
import 'composer_fixture.dart';

const _host = ['https://files.example.test/put'];
final List<int> _words = utf8.encode('words');

void main() {
  Future<ComposerFixture> start(WidgetTester tester) async {
    final it = await ComposerFixture.start(tester);
    await it.know(fileHosts: _host);
    await it.show();
    return it;
  }

  List<String> filesIn(ComposerFixture it) => [
    for (final file in it.drafts.read(server, '#garden').attachments)
      file.split('/').last,
  ];

  testWidgets('files join what was typed, and the reader takes one back', (
    tester,
  ) async {
    final it = await start(tester);
    await it.focus();
    await it.keyboardSays('look');
    await it.attach({'cat.png': onePixelPng, 'notes.txt': _words});
    expect(it.text, 'look');
    expect(find.text('cat.png'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
    final cat = it.drafts.fileOf(
      it.drafts.read(server, '#garden').attachments.first,
    );
    await tester.tap(find.byTooltip('Remove attachment\ncat.png'));
    await tester.pump();
    expect(find.text('cat.png'), findsNothing);
    expect(filesIn(it), ['notes.txt']);
    expect(cat.existsSync(), isFalse);

    await it.leave();
    await it.show();
    await it.hearFromEngine();
    expect(it.text, 'look');
    expect(find.text('notes.txt'), findsOneWidget);
  });

  testWidgets('a file alone can be sent, and says why it came back', (
    tester,
  ) async {
    final it = await start(tester);
    await it.attach({'notes.txt': _words});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(find.text('notes.txt'), findsNothing);
    expect(it.session.outbox.to('#garden'), hasLength(1));
    expect(find.byTooltip('Write a sent message again'), findsNothing);

    await it.focus();
    await it.keyboardSays('typed since');
    await it.finishUploads();
    expect(find.text('notes.txt'), findsOneWidget);
    expect(it.text, 'typed since');
    expect(find.textContaining('Could not reach the file host'), findsOne);
    expect(it.sent, isEmpty);
    await it.keyboardSays('typed since then');
    expect(find.textContaining('Could not reach the file host'), findsNothing);
  });

  testWidgets('the focus goes to the next file, and then to the field', (
    tester,
  ) async {
    final it = await start(tester);
    await it.attach({'cat.png': onePixelPng, 'notes.txt': _words});
    Future<void> removeWithKeys(String name) async {
      final button = find.byTooltip('Remove attachment\n$name');
      Focus.of(
        tester.element(
          find.descendant(of: button, matching: find.byType(Icon)),
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
    }

    await removeWithKeys('cat.png');
    expect(find.text('cat.png'), findsNothing);
    final focused = find.byElementPredicate(
      (it) => it == FocusManager.instance.primaryFocus!.context,
    );
    expect(
      find.ancestor(
        of: focused,
        matching: find.byTooltip('Save file\nnotes.txt'),
      ),
      findsOne,
    );
    await removeWithKeys('notes.txt');
    expect(tester.widget<TextField>(it.field).focusNode!.hasFocus, isTrue);
  });

  testWidgets('a text that can hold a password never reaches the disk', (
    tester,
  ) async {
    final it = await start(tester);
    await it.focus();
    await it.keyboardSays('identify hunter2');
    await it.attach({'notes.txt': _words});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.session.outbox.to('#garden'), hasLength(1));
    expect(
      it.values.of(Setting.outgoing, server: server, chat: '#garden').value,
      isEmpty,
    );
    await it.finishUploads();
    expect(it.text, 'identify hunter2');
  });

  for (final (name, state, isOffered) in const [
    ('that is lost', EncryptionStateStopped(reason: .sessionLost), true),
    ('that nobody answered', EncryptionStateStopped(reason: .noResponse), true),
    ('on its way', EncryptionStateNegotiating(), true),
    (
      'that they ended',
      EncryptionStateEstablished(verified: false, peerClosed: true),
      true,
    ),
    ('that they declined', EncryptionStateStopped(reason: .rejected), false),
    (
      'with a changed key',
      EncryptionStateKeyChanged(previousSafetyNumber: oldNumber),
      false,
    ),
  ]) {
    final what = isOffered ? 'files and the microphone' : 'no files';
    testWidgets('a lock $name offers $what', (tester) async {
      final it = await start(tester);
      final attach = find.byTooltip('Attach');
      final record = find.byTooltip('Record voice message');
      await it.know(
        fileHosts: _host,
        targets: [
          targetOf('#garden'),
          targetOf('bob', encryption: state),
        ],
      );
      await tester.pump();
      expect(attach, findsOne);
      expect(record, findsOne);
      it.answering.value = messageOf('bob', 'psst', context: '#garden');
      await tester.pump();
      expect(attach, isOffered ? findsOne : findsNothing);
      expect(record, isOffered ? findsOne : findsNothing);
      await it.know(targets: [targetOf('bob', encryption: state)]);
      await tester.pump();
      expect(attach, findsNothing);
      expect(record, findsNothing);
    });
  }

  testWidgets('a command leaves the files where they are', (tester) async {
    final it = await start(tester);
    await it.focus();
    await it.keyboardSays('/me waves');
    await it.attach({'notes.txt': _words});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.single.text, 'waves');
    expect(it.session.outbox.to('#garden'), isEmpty);
    expect(filesIn(it), ['notes.txt']);
  });

  testWidgets('the message waits for a file that is not ready', (tester) async {
    final it = await start(tester);
    await it.focus();
    await it.keyboardSays('look');
    it.startAttaching({'cat.png': onePixelPng});
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(it.sendButton);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(it.sent, isEmpty);
    expect(it.text, 'look');
    await it.finishAttaching();
    await tester.tap(it.sendButton);
    expect(it.session.outbox.to('#garden').single.names, ['cat.png']);
    await it.finishUploads();
  });

  testWidgets('a file waits for the connection, unless the reader changes '
      'what they send', (tester) async {
    final it = await start(tester);
    Future<void> sendOffline() async {
      await it.know(phase: .disconnected, targets: [], fileHosts: _host);
      await tester.tap(it.sendButton);
      await tester.pump();
      expect(find.text('Sends when the chat is ready'), findsOne);
    }

    await it.attach({'cat.png': onePixelPng, 'notes.txt': _words});
    await sendOffline();
    await tester.tap(find.byTooltip('Remove attachment\ncat.png'));
    await it.know(fileHosts: _host);
    expect(it.session.outbox.to('#garden'), isEmpty);
    expect(filesIn(it), ['notes.txt']);

    await sendOffline();
    await it.know(fileHosts: _host);
    await it.finishUploads();
    expect(find.textContaining('Could not reach the file host'), findsOne);
    expect(filesIn(it), ['notes.txt']);
  });

  testWidgets('a reply comes back with its files', (tester) async {
    final it = await start(tester);
    it.answering.value = messageOf(
      'bob',
      'where is the cat?',
      context: '#garden',
    );
    await tester.pump();
    await it.attach({'cat.png': onePixelPng});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.answering.value, isNull);
    await it.finishUploads();
    expect(it.drafts.read(server, '#garden').answered?.readers, 'bob');
    expect(find.text('Message bob'), findsWidgets);
  });

  testWidgets('what came back is answered before a newer reply', (
    tester,
  ) async {
    final it = await start(tester);
    it.answering.value = messageOf('bob', 'first', context: '#garden');
    await tester.pump();
    await it.attach({'cat.png': onePixelPng});
    await tester.tap(it.sendButton);
    await tester.pump();
    it.answering.value = messageOf('eve', 'second', msgid: 'm2');
    await tester.pump();
    await it.finishUploads();
    expect(it.answering.value, isNull);
    expect(it.drafts.read(server, '#garden').answered?.readers, 'bob');
  });

  testWidgets('saves a file to the downloads', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('world.obby.mobile/downloads'),
      (call) async {
        calls.add(call);
        return true;
      },
    );
    await findDownloads();
    final it = await start(tester);
    await it.attach({'notes.txt': _words});
    await tester.tap(find.byTooltip('Save file\nnotes.txt'));
    await tester.pump();
    expect(calls.last.arguments, containsPair('name', 'notes.txt'));
    expect(calls.last.arguments, containsPair('mimeType', 'text/plain'));
    expect(find.text('Saved'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('a draft with files opens with them', (tester) async {
    final it = await start(tester);
    await it.leave();
    await it.attach({'notes.txt': _words});
    expect(it.drafts.read(server, '#garden'), isA<Draft>());
    await it.show();
    expect(find.text('notes.txt'), findsOneWidget);
    expect(
      tester
          .getSize(find.widgetWithIcon(IconButton, Icons.close_rounded))
          .height,
      48,
    );
  });

  testWidgets('a text waits until the command is sent', (tester) async {
    final it = await start(tester);
    await it.focus();
    void share(String text) =>
        it.drafts.add(server, '#garden', Draft(text: text), isKept: true);

    await it.keyboardSays('/msg bob hi');
    share('for the garden');
    share('and more');
    await it.hearFromEngine();
    expect(it.text, '/msg bob hi');
    await it.leave();
    await it.show();
    await it.focus();
    expect(it.text, '/msg bob hi');
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.sent.single.target, 'bob');
    expect(it.sent.single.text, 'hi');
    expect(it.text, 'for the garden\nand more');

    await it.keyboardSays('/join');
    share('//behind');
    await it.hearFromEngine();
    await it.keyboardSays('join');
    await tester.pump();
    expect(it.text, 'join\n/behind');
    expect(it.value.selection.baseOffset, 'join'.length);
  });

  testWidgets('the caret stays in a draft that got shorter', (tester) async {
    final it = await start(tester);
    await it.focus();
    await it.keyboardSays('a long text');
    it.drafts
      ..hold(server, '#garden', const Draft())
      ..add(server, '#garden', const Draft(text: 'x'), isKept: true);
    await it.hearFromEngine();
    expect(it.text, 'x');
    expect(tester.takeException(), isNull);
  });
}
