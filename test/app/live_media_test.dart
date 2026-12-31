import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/media/chat_picture.dart';

import '../data/net/sample_files.dart';
import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import 'live_app.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  testWidgets('a chat shows the pictures and the emoji of its file host, '
      'without asking twice', (tester) async {
    final asked = <String>[];
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    host.defaultResponseHeaders.clear();
    host.listen((request) {
      asked.add(request.uri.path);
      request.response.add(
        request.uri.path == '/pack.json'
            ? '{"emoji": {"wave": {"url": "wave.png"}}}'.codeUnits
            : onePixelPng,
      );
      unawaited(request.response.close());
    });
    final files = 'http://127.0.0.1:${host.port}';
    final tea = HistoryServer()..add(1);
    final server = await ScriptedServer.start(
      offers: HistoryServer.offers,
      answer: (client, line) {
        if (line.startsWith('USER')) {
          client.say(
            ':irc.test 005 maya draft/FILEHOST=$files '
            'draft/EMOJI=$files/pack.json :are supported',
          );
        }
        return tea.answer(client, line);
      },
    );
    final folders = await phoneOn(
      server.port,
      change: (values) =>
          values.of(Setting.openChat, server: 'one').value = '#tea',
    );
    int shown() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .where((it) => it.image != null)
        .length;

    await tester.open(folders);
    await tester.until(() => hasJoined(server, '#tea'));
    server.clients.last
      ..say('@msgid=p :bob!u@h PRIVMSG #tea :$files/a.png')
      ..say('@msgid=e :bob!u@h PRIVMSG #tea :hello :wave:');
    await tester.until(() => shown() == 2);
    expect(find.byType(ChatPicture), findsOne);
    expect(find.byType(SmallPicture), findsOne);
    expect(asked, unorderedEquals(['/a.png', '/pack.json', '/wave.png']));
    await tester.leave();
  });
}
