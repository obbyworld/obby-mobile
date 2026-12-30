import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/drafts.dart';

void main() {
  late Directory folder;
  late Directory picker;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('drafts');
    picker = Directory.systemTemp.createTempSync('picker');
    addTearDown(() => folder.deleteSync(recursive: true));
    addTearDown(() => picker.deleteSync(recursive: true));
  });

  File picked(String name) =>
      File('${picker.path}/$name')..writeAsStringSync('content of $name');

  bool isOnDisk(String text) => folder
      .listSync(recursive: true)
      .whereType<File>()
      .any((file) => file.readAsStringSync().contains(text));

  test('a draft survives a restart with its reply and attachments', () async {
    final drafts = Drafts.open(folder);
    final source = picked('cat.png');
    final attachment = await drafts.attach(source, Keeping.saved);
    source.deleteSync();
    drafts.write(
      'home',
      '#general',
      Keeping.saved,
      Draft(text: 'look', replyTo: 'a', attachments: [attachment]),
    );
    await drafts.file.save();

    final draft = Drafts.open(folder).read('home', '#general');
    expect(draft.text, 'look');
    expect(draft.replyTo, 'a');
    expect(draft.attachments.single.path, endsWith('/cat.png'));
    expect(draft.attachments.single.readAsStringSync(), 'content of cat.png');
    expect(Drafts.open(folder).read('home', '#other').isEmpty, isTrue);
  });

  for (final keeping in [Keeping.encrypted, Keeping.service]) {
    test('a draft of a chat that is ${keeping.name} stays in memory', () async {
      final drafts = Drafts.open(folder)
        ..write('home', 'bob', Keeping.saved, const Draft(text: 'open words'));
      final source = picked('secret.png');
      final attachment = await drafts.attach(source, keeping);
      expect(attachment.path, source.path);
      drafts.write(
        'home',
        'bob',
        keeping,
        Draft(text: 'secret words', attachments: [attachment]),
      );
      await drafts.file.save();
      expect(drafts.read('home', 'bob').text, 'secret words');
      expect(isOnDisk('words'), isFalse);
      expect(isOnDisk('content of'), isFalse);
    });
  }

  test('files that no draft uses are deleted at the next start', () async {
    final drafts = Drafts.open(folder);
    final attachment = await drafts.attach(picked('cat.png'), Keeping.saved);
    drafts
      ..write(
        'home',
        '#general',
        Keeping.saved,
        Draft(attachments: [attachment]),
      )
      ..write('home', '#general', Keeping.saved, const Draft());
    await drafts.file.save();
    expect(attachment.existsSync(), isTrue);
    Drafts.open(folder);
    expect(attachment.existsSync(), isFalse);
  });

  test('files stay when the drafts themselves are damaged', () async {
    final attachment = await Drafts.open(folder)
        .attach(picked('cat.png'), Keeping.saved);
    File('${folder.path}/drafts.json').writeAsStringSync('{');
    expect(Drafts.open(folder).file.damaged, isNotNull);
    expect(attachment.existsSync(), isTrue);
  });

  test('forgetting a server removes its drafts and their files only', () async {
    final drafts = Drafts.open(folder);
    Future<File> save(String server) async {
      final file = await drafts.attach(picked('$server.png'), Keeping.saved);
      drafts.write(
        server,
        '#general',
        Keeping.saved,
        Draft(text: server, attachments: [file]),
      );
      return file;
    }

    final home = await save('home');
    final work = await save('work');
    drafts.forget('home');
    await drafts.file.save();
    expect(home.existsSync(), isFalse);
    expect(work.existsSync(), isTrue);
    expect(drafts.read('home', '#general').isEmpty, isTrue);
    expect(drafts.read('work', '#general').text, 'work');
    expect(isOnDisk('home'), isFalse);
  });
}
