import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/outgoing_strip.dart';

import '../../data/net/sample_files.dart';
import 'composer/composer_fixture.dart';

void main() {
  testWidgets('a message with files has a row until it is out or stopped', (
    tester,
  ) async {
    final it = await ComposerFixture.start(tester);
    await it.know(fileHosts: ['https://files.example.test/put']);
    await it.show(
      messages: Column(children: [OutgoingStrip(it.session.outbox, '#Garden')]),
    );
    final strip = find.byType(OutgoingStrip);
    Finder inStrip(Finder finder) =>
        find.descendant(of: strip, matching: finder);
    final cancel = find.byTooltip('Cancel upload\ncat.png');

    await it.attach({'cat.png': onePixelPng});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(inStrip(find.text('cat.png')), findsOne);
    expect(tester.getSize(inStrip(find.byType(IconButton))).height, 48);
    await tester.tap(cancel);
    await it.finishUploads();
    await tester.pump();
    expect(tester.getSize(strip).height, 0);
    expect(find.text('cat.png'), findsOne);

    await it.attach({'notes.txt': 'words'.codeUnits});
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(inStrip(find.text('Uploading 2 files')), findsOne);
    await it.finishUploads();
  });
}
