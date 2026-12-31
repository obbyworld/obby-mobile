import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';

import '../engine/engine_fixture.dart';
import 'live_app.dart';
import 'saved_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  /// Two servers, of which only the first one has a file host.
  Future<AppFolders> phone() async {
    final folders = newFolders();
    await saveValues(folders, (values) {
      saveServer(
        values,
        'one',
        name: 'Fernwood',
        port: 1,
        isSecure: true,
        channels: ['#tea', '#design'],
      );
      saveServer(values, 'two', name: 'Dunes', port: 1, channels: ['#sand']);
      values.of(Setting.fileHosts, server: 'one').value = [
        'https://files.example.test',
      ];
    });
    return folders;
  }

  Draft draftIn(WidgetTester tester, String server, String chat) {
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    final session = startup.connections![server]!;
    return startup.drafts.read(server, session.fold(chat));
  }

  File newFile(String content) {
    final folder = Directory.systemTemp.createTempSync('shared');
    addTearDown(() => folder.deleteSync(recursive: true));
    return File('${folder.path}/1')..writeAsStringSync(content);
  }

  bool isEnabled(WidgetTester tester, String chat) =>
      tester.widget<ListTile>(find.widgetWithText(ListTile, chat)).enabled;

  testWidgets('a text that starts the app joins the draft of a chat', (
    tester,
  ) async {
    await tester.open(
      await phone(),
      shared: Stream.value((files: [], text: 'look at this', isComplete: true)),
    );
    await tester.untilShown('Choose a chat');
    expect(isEnabled(tester, '#tea'), isTrue);
    await tester.tapText('#sand');
    await tester.untilShown('look at this');
    expect(draftIn(tester, 'two', '#sand').text, 'look at this');
    await tester.leave();
  });

  testWidgets('a file goes where a host takes it, under a safe name', (
    tester,
  ) async {
    final file = newFile('words');
    await tester.open(
      await phone(),
      shared: Stream.value((
        files: [(file: file, name: '../../notes.txt')],
        text: '',
        isComplete: false,
      )),
    );
    await tester.untilShown('Choose a chat');
    expect(find.textContaining('Share fewer or smaller files'), findsOne);
    expect(isEnabled(tester, '#sand'), isFalse);
    expect(find.text('This server does not support that'), findsOne);
    await tester.enterText(find.byType(TextField).last, 'TEA');
    await tester.until(() => find.text('#design').evaluate().isEmpty);
    await tester.tapText('#tea');
    await tester.until(
      () => draftIn(tester, 'one', '#tea').attachments.isNotEmpty,
    );
    expect(
      draftIn(tester, 'one', '#tea').attachments.single,
      endsWith('/_.._notes.txt'),
    );
    expect(file.existsSync(), isFalse);
    await tester.leave();
  });

  testWidgets('nothing stays of what the reader does not want', (tester) async {
    final (first, second) = (newFile('a'), newFile('b'));
    final shared = StreamController<Shared>();
    await tester.open(await phone(), shared: shared.stream);
    shared.add((
      files: [(file: first, name: 'a.txt')],
      text: '',
      isComplete: true,
    ));
    await tester.untilShown('Choose a chat');
    shared.add((
      files: [(file: second, name: 'b.txt')],
      text: '',
      isComplete: true,
    ));
    await tester.until(() => !first.existsSync());
    expect(second.existsSync(), isTrue);
    await tester.until(() => find.text('Choose a chat').evaluate().length == 1);
    await tester.tapAt(const Offset(10, 10));
    await tester.until(() => !second.existsSync());
    expect(draftIn(tester, 'one', '#tea').isEmpty, isTrue);
    await tester.leave();
  });
}
