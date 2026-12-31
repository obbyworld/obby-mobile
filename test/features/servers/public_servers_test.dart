import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/features/servers/public_servers.dart';

import '../../../tool/leak_chat/canary.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Canary canary;
  late Directory folder;
  late Gate gate;
  late PublicServers list;

  setUp(() async {
    canary = await Canary.start();
    folder = await Directory.systemTemp.createTemp('gate');
    gate = Gate(cacheDirectory: folder, network: canary.network);
    list = PublicServers(gate, address: 'https://list.example.test/main/');
  });
  tearDown(() async {
    gate.close();
    await canary.stop();
    await folder.delete(recursive: true);
  });

  void answerWith(Object? json) => canary.answer = (request) {
    request.response.headers.contentType = ContentType.text;
    request.response.write(jsonEncode(json));
  };

  PublicServer? read(Map<String, Object?> json) =>
      PublicServer.fromJson(json, base: list.base);

  test('only the list itself is asked for', () async {
    answerWith([
      {
        'name': 'Fernwood',
        'description': 'Plants and tea',
        'ircs': 'ircs://irc.fernwood.example:7000',
        'users': 1200,
        'channels': null,
        'icon': 'server-icons/fernwood.png',
      },
    ]);
    await list.refresh();
    expect(canary.requests.map((request) => request.path), [
      '/main/servers.json',
    ]);
    final server = list.servers!.single;
    expect((server.name, server.description), ('Fernwood', 'Plants and tea'));
    expect(
      (server.link.host, server.link.port, server.link.isSecure),
      ('irc.fernwood.example', 7000, true),
    );
    expect((server.users, server.channels), (1200, null));
    expect(
      server.icon,
      'https://list.example.test/main/server-icons/fernwood.png',
    );
  });

  test('an entry without an encrypted address is left out', () async {
    answerWith([
      {'name': 'Plain', 'ircs': 'irc://irc.example.org'},
      {'name': 'Web', 'ircs': 'https://irc.example.org'},
      {'name': '', 'ircs': 'ircs://irc.example.org'},
      {'name': 'None'},
      {'name': 7, 'ircs': 'ircs://irc.example.org'},
      'text',
      null,
      {'name': 'Good', 'ircs': 'ircs://irc.example.org', 'users': 'many'},
    ]);
    await list.refresh();
    expect(list.servers!.map((server) => server.name), ['Good']);
    expect(list.servers!.single.users, isNull);
  });

  for (final icon in [
    'https://other.example.test/a.png',
    '//other.example.test/a.png',
    '/a.png',
    '../a.png',
    '%2e%2e/a.png',
    'http://list.example.test/main/a.png',
    'data:image/png;base64,AAAA',
    7,
  ]) {
    test('an icon at $icon is outside the list', () {
      final server = read({
        'name': 'A',
        'ircs': 'ircs://irc.example.org',
        'icon': icon,
      });
      expect(server!.icon, isNull);
    });
  }

  test('the shipped list asks no host and has no old numbers', () async {
    await list.open();
    expect(canary.requests, isEmpty);
    expect(list.servers, isNotEmpty);
    for (final server in list.servers!) {
      expect((server.users, server.channels, server.icon), (null, null, null));
    }
  });

  test('a list that did not come leaves the one we have', () async {
    await list.open();
    final shipped = list.servers;
    await list.refresh();
    expect((list.hasFailed, list.servers), (true, shipped));
    canary.answer = (request) => request.response.write('no list');
    await list.refresh();
    expect((list.hasFailed, list.servers), (true, shipped));
    answerWith([]);
    await list.refresh();
    expect(list.hasFailed, isFalse);
    expect(list.servers, isEmpty);
  });
}
