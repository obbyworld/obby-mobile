import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

void main() {
  late Directory folder;
  late Directory picker;
  late ValueStore values;
  late Drafts drafts;

  void reopen() {
    values = ValueStore.open(File('${folder.path}/values.json'));
    drafts = Drafts.open(values, Directory('${folder.path}/attachments'));
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('drafts');
    picker = Directory.systemTemp.createTempSync('picker');
    addTearDown(() => folder.deleteSync(recursive: true));
    addTearDown(() => picker.deleteSync(recursive: true));
    reopen();
  });

  File picked(String name) =>
      File('${picker.path}/$name')..writeAsStringSync('content of $name');

  bool isOnDisk(String text) => folder
      .listSync(recursive: true)
      .whereType<File>()
      .any((file) => file.readAsStringSync().contains(text));

  test('a draft survives a restart with its reply and attachments', () async {
    final source = picked('cat.png');
    final attachment = await drafts.attach(source, Keeping.saved);
    source.deleteSync();
    drafts.write(
      'home',
      '#general',
      Keeping.saved,
      Draft(text: 'look', replyTo: 'a', attachments: [attachment]),
    );
    await values.file.save();

    reopen();
    final draft = drafts.read('home', '#general');
    expect(draft.text, 'look');
    expect(draft.replyTo, 'a');
    final file = drafts.fileOf(draft.attachments.single);
    expect(file.path, endsWith('/cat.png'));
    expect(file.readAsStringSync(), 'content of cat.png');
    expect(drafts.read('home', '#other').isEmpty, isTrue);
  });

  for (final keeping in [Keeping.never, Keeping.historyOff]) {
    test('a draft of a chat with ${keeping.name} stays in memory', () async {
      final copy = await drafts.attach(picked('open.png'), Keeping.saved);
      drafts.write(
        'home',
        'bob',
        Keeping.saved,
        Draft(text: 'open words', attachments: [copy]),
      );
      final source = picked('secret.png');
      final attachment = await drafts.attach(source, keeping);
      drafts.write(
        'home',
        'bob',
        keeping,
        Draft(text: 'secret words', attachments: [copy, attachment]),
      );
      await values.file.save();
      final draft = drafts.read('home', 'bob');
      expect(draft.text, 'secret words');
      expect(drafts.fileOf(draft.attachments.single).path, source.path);
      expect(isOnDisk('words'), isFalse);
      expect(isOnDisk('content of'), isFalse);
      expect(source.existsSync(), isTrue);
    });
  }

  test('copies that no draft uses are deleted at the next start', () async {
    final attachment = await drafts.attach(picked('cat.png'), Keeping.saved);
    drafts
      ..write(
        'home',
        '#general',
        Keeping.saved,
        Draft(attachments: [attachment]),
      )
      ..write('home', '#general', Keeping.saved, const Draft());
    await values.file.save();
    expect(drafts.fileOf(attachment).existsSync(), isTrue);
    reopen();
    expect(drafts.fileOf(attachment).existsSync(), isFalse);
  });

  test('copies stay when the drafts themselves are damaged', () async {
    final attachment = await drafts.attach(picked('cat.png'), Keeping.saved);
    File('${folder.path}/values.json').writeAsStringSync('{');
    reopen();
    expect(values.file.damaged, isNotNull);
    expect(drafts.fileOf(attachment).existsSync(), isTrue);
  });

  test('forgetting a server deletes its copies only', () async {
    Future<File> save(String server) async {
      final copy = await drafts.attach(picked('$server.png'), Keeping.saved);
      drafts.write(
        server,
        '#general',
        Keeping.saved,
        Draft(text: server, attachments: [copy]),
      );
      return drafts.fileOf(copy);
    }

    final home = await save('home');
    final work = await save('work');
    drafts
      ..write('home', 'bob', Keeping.never, const Draft(text: 'secret'))
      ..forgetServer('home')
      ..forgetServer('home');
    expect(home.existsSync(), isFalse);
    expect(work.existsSync(), isTrue);
    expect(drafts.read('home', 'bob').isEmpty, isTrue);
    expect(drafts.read('work', '#general').text, 'work');
  });

  test('nothing outside our own folder is ever deleted', () async {
    final picture = picked('cat.png');
    final settings = File('${folder.path}/keep.txt')..writeAsStringSync('keep');
    final attachments = [
      picture.path,
      '../keep.txt',
      '../../${picker.uri.pathSegments.reversed.elementAt(1)}/cat.png',
      '.',
      '',
      'x/../../keep.txt',
    ];
    final other = await drafts.attach(picked('other.png'), Keeping.saved);
    for (final keeping in [Keeping.saved, Keeping.never]) {
      drafts.write('home', 'bob', keeping, Draft(attachments: attachments));
    }
    values.of(Setting.draft, server: 'home', chat: 'bob').value = Draft(
      attachments: attachments,
    );
    drafts.forgetServer('home');
    expect(picture.existsSync(), isTrue);
    expect(settings.existsSync(), isTrue);
    expect(drafts.fileOf(other).existsSync(), isTrue);
  });
}
