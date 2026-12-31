import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';

import '../../../data/net/sample_files.dart';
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
    await tester.tap(find.byTooltip('Remove attachment').first);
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
    await tester.tap(find.byTooltip('Save file'));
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
}
