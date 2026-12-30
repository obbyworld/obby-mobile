import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/messages.dart';

void main() {
  final replies = <ChatMessage>[];
  final copied = <String>[];

  setUp(() {
    replies.clear();
    copied.clear();
  });

  Future<void> show(
    WidgetTester tester,
    String text, {
    Size size = const Size(360, 800),
    double textScale = 1,
    String? msgid = 'a',
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call case MethodCall(
          method: 'Clipboard.setData',
          arguments: {'text': final String text},
        )) {
          copied.add(text);
        }
        return null;
      },
    );
    final scope = demoScope(onReply: replies.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [
              for (final line in linesOf(
                demoSaved([demoMessage('ada', text, msgid: msgid)]),
                fold: scope.fold,
                shows: (_) => true,
              ))
                ChatRow(line, scope: scope),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Read all'));
    await tester.pumpAndSettle();
  }

  String lines(int count) =>
      [for (var line = 1; line <= count; line++) 'line $line'].join('\n');

  testWidgets('a message that nearly fits is shown whole', (tester) async {
    await show(tester, lines(9));
    expect(find.text('Read all').hitTestable(), findsNothing);
    expect(tester.getSize(find.byType(ChatRow)).height, greaterThan(9 * 24));
  });

  testWidgets('a long one is cut in the first frame', (tester) async {
    await show(tester, lines(100));
    expect(find.text('Read all'), findsOne);
    expect(tester.getSize(find.byType(ChatRow)).height, lessThan(300));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ChatRow)).height, lessThan(300));
  });

  testWidgets('a link below the cut cannot be hit', (tester) async {
    await show(tester, '${lines(30)}\nhttps://example.org');
    final row = tester.getRect(find.byType(ChatRow));
    await tester.tapAt(row.bottomLeft + const Offset(100, 200));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('the reader has everything, and more than a row may lay out', (
    tester,
  ) async {
    await show(tester, '${'word ' * 2000}end');
    await open(tester);
    final whole = tester.widget<MessageText>(find.byType(MessageText).last);
    expect(whole.message.isCut, isFalse);
    expect(whole.message.oneLine, endsWith('end'));
  });

  testWidgets('the reader replies and copies', (tester) async {
    await show(tester, lines(20));
    await open(tester);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(replies, hasLength(1));
    expect(find.text('Reply'), findsNothing);
    await open(tester);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [lines(20)]);
  });

  testWidgets('without a message id there is no reply', (tester) async {
    await show(tester, lines(20), msgid: null);
    await open(tester);
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Copy'), findsOne);
  });

  testWidgets('any text can be selected from the sheet', (tester) async {
    await show(tester, 'short words');
    await tester.longPress(find.byType(MessageText));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select text'));
    await tester.pumpAndSettle();
    final text = tester.getTopLeft(find.byType(MessageText).last);
    await tester.longPressAt(text + const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
    expect(copied, ['short']);
  });

  for (final (size, scale) in [
    (const Size(320, 640), 2.0),
    (const Size(800, 360), 1.0),
    (const Size(1180, 820), 1.0),
  ]) {
    testWidgets('fits $size at $scale', (tester) async {
      await show(tester, lines(60), size: size, textScale: scale);
      await open(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Reply').hitTestable(), findsOne);
    });
  }
}
