import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

import '../net/sample_files.dart';

void main() {
  late Directory folder;
  late Directory picker;
  late ValueStore values;
  late Drafts drafts;

  void reopen() {
    values = ValueStore.open(File('${folder.path}/values.json'));
    values.of(Setting.servers).value = ['home', 'work'];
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

  test('the folder of a copy goes with its last file', () async {
    final copies = Directory('${picker.path}/hand_over1')..createSync();
    final [cat, dog] = [
      for (final name in ['cat.txt', 'dog.txt'])
        File('${copies.path}/$name')..writeAsStringSync(name),
    ];
    await drafts.attach(cat);
    expect(dog.existsSync(), isTrue);
    await drafts.attach(dog);
    expect(copies.existsSync(), isFalse);
    await drafts.attach(picked('open.txt'));
    expect(picker.existsSync(), isTrue);
  });

  test('a draft survives a restart with its reply and attachments', () async {
    final source = picked('cat.txt');
    final attachment = await drafts.attach(source);
    expect(source.existsSync(), isFalse);
    drafts.write(
      'home',
      '#general',
      Draft(
        text: 'look',
        answered: (msgid: 'a', readers: 'bob', isWhisper: true),
        attachments: [attachment],
      ),
      isKept: true,
    );
    await values.file.save();

    reopen();
    final draft = drafts.read('home', '#general');
    expect(draft.text, 'look');
    expect(draft.answered, (msgid: 'a', readers: 'bob', isWhisper: true));
    final file = drafts.fileOf(draft.attachments.single);
    expect(file.path, endsWith('/cat.txt'));
    expect(file.readAsStringSync(), 'content of cat.txt');
    expect(drafts.read('home', '#other').isEmpty, isTrue);
  });

  test('a draft that may not be saved stays in memory', () async {
    final copy = await drafts.attach(picked('open.txt'));
    drafts.write(
      'home',
      'bob',
      Draft(text: 'open words', attachments: [copy]),
      isKept: true,
    );
    final attachment = await drafts.attach(picked('secret.txt'));
    drafts.write(
      'home',
      'bob',
      Draft(text: 'secret words', attachments: [copy, attachment]),
      isKept: false,
    );
    await values.file.save();
    final draft = drafts.read('home', 'bob');
    expect(draft.text, 'secret words');
    expect(draft.attachments, [copy, attachment]);
    expect(isOnDisk('words'), isFalse);
    reopen();
    expect(drafts.read('home', 'bob').isEmpty, isTrue);
    expect(isOnDisk('content of'), isFalse);
  });

  group('a message on its way', () {
    Future<Draft> send({bool isKept = true}) async {
      final sent = Draft(
        text: 'look',
        attachments: [await drafts.attach(picked('cat.txt'))],
      );
      drafts.send('home', '#tea', sent, isKept: isKept);
      return sent;
    }

    test('is a draft again after the app was ended', () async {
      final sent = await send();
      drafts.write('home', '#tea', const Draft(text: 'later'), isKept: true);
      await values.file.save();
      reopen();
      final draft = drafts.read('home', '#tea');
      expect(draft.text, 'look\nlater');
      expect(draft.attachments, sent.attachments);
      reopen();
      expect(drafts.read('home', '#tea').text, 'look\nlater');
    });

    test('leaves nothing on the disk when the chat may not', () async {
      await send(isKept: false);
      await values.file.save();
      expect(isOnDisk('look'), isFalse);
      reopen();
      expect(isOnDisk('content of'), isFalse);
    });

    test('leaves no file once the chat has it', () async {
      final sent = await send();
      drafts.forget('home', '#tea', sent.attachments);
      await values.file.save();
      expect(isOnDisk('content of'), isFalse);
      reopen();
      expect(drafts.read('home', '#tea').isEmpty, isTrue);
    });

    test('follows its chat to a new name', () async {
      final sent = await send();
      drafts.renameChat('home', '#tea', '#cake', fold: (name) => name);
      await values.file.save();
      reopen();
      expect(drafts.read('home', '#tea').isEmpty, isTrue);
      expect(drafts.read('home', '#cake').attachments, sent.attachments);
    });

    test('tells the composer when it comes back', () async {
      final sent = await send();
      final before = drafts.changes.value;
      drafts.giveBack('home', '#tea', sent.attachments, sent, isKept: true);
      expect(drafts.changes.value, isNot(before));
      expect(drafts.read('home', '#tea').text, 'look');
    });
  });

  test(
    'a chat tells when a draft begins and ends, not for every key',
    () async {
      final isWaiting = drafts.isWaiting('home', '#general');
      final told = <bool>[];
      isWaiting.addListener(() => told.add(isWaiting.value));
      void type(String text) =>
          drafts.hold('home', '#general', Draft(text: text));
      void pause(String text, {bool isKept = true}) =>
          drafts.write('home', '#general', Draft(text: text), isKept: isKept);

      type(' ');
      pause(' ');
      expect(told, isEmpty);
      type('h');
      expect(told, [true]);
      type('he');
      pause('he');
      type('hel');
      pause('hel', isKept: false);
      expect(told, [true]);
      type('');
      pause('');
      expect(told, [true, false]);

      final memo = await drafts.attach(picked('voice-message.aac'));
      drafts.add('home', '#general', Draft(attachments: [memo]), isKept: true);
      expect(told, [true, false, true]);
      drafts.forgetChat('home', '#general');
      expect(told, [true, false, true, false]);
    },
  );

  test(
    'a draft waits after a restart, and under the new name of its chat',
    () async {
      drafts
        ..write('home', 'theo', const Draft(text: 'hello'), isKept: true)
        ..write(
          'home',
          '#general',
          const Draft(answered: (msgid: 'm1', readers: null, isWhisper: false)),
          isKept: true,
        );
      await values.file.save();
      reopen();
      final before = drafts.isWaiting('home', 'theo');
      final after = drafts.isWaiting('home', 'theodor');
      expect((before.value, after.value), (true, false));
      drafts.renameChat('home', 'theo', 'theodor', fold: (name) => name);
      expect((before.value, after.value), (false, true));
      expect(drafts.isWaiting('home', '#general').value, isFalse);
    },
  );

  test('deleting the files leaves the texts', () async {
    Future<void> write(String chat, {required bool isKept}) async =>
        drafts.write(
          'home',
          chat,
          Draft(
            text: chat,
            attachments: [await drafts.attach(picked('a.txt'))],
          ),
          isKept: isKept,
        );
    await write('#tea', isKept: true);
    await write('bob', isKept: false);
    await write('#cake', isKept: true);
    drafts.deleteFiles('home');
    for (final chat in ['#tea', 'bob', '#cake']) {
      final draft = drafts.read('home', chat);
      expect((draft.text, draft.attachments.length), (chat, 0));
    }
    expect(isOnDisk('content of'), isFalse);
  });

  test(
    'a file that we cannot clean stays whole, and is no clean one',
    () async {
      final picture = picked('cat.jpg');
      final before = picture.readAsBytesSync();
      final attachment = await drafts.attach(picture);
      expect(drafts.isClean(attachment), isFalse);
      expect(drafts.fileOf(attachment).path, endsWith('/cat.jpg'));
      expect(drafts.fileOf(attachment).readAsBytesSync(), before);
      expect(drafts.isClean(await drafts.attach(picked('a.txt'))), isTrue);
    },
  );

  test('a photo gets our name, and the ending of what it is', () async {
    final photo = File('${picker.path}/IMG_20260102.heic')
      ..writeAsBytesSync(onePixelPng);
    final attachment = await drafts.attach(photo, name: 'photo-1');
    expect(drafts.fileOf(attachment).path, endsWith('/photo-1.png'));
  });

  for (final (typed, more, both) in [
    ('/join #cake', 'a text', (text: '/join #cake', later: 'a text')),
    ('words', '//etc/hosts', (text: 'words\n/etc/hosts', later: '')),
    ('//etc/hosts', 'a text', (text: '//etc/hosts\na text', later: '')),
    ('/away', '//etc/hosts', (text: '/away', later: '//etc/hosts')),
  ]) {
    test('$more goes behind $typed', () {
      drafts
        ..hold('home', '#tea', Draft(text: typed))
        ..add('home', '#tea', Draft(text: more), isKept: true);
      final Draft(:text, :later) = drafts.read('home', '#tea');
      expect((text: text, later: later), both);
    });
  }

  group('a new name', () {
    const Answered toAll = (msgid: 'a', readers: null, isWhisper: false);
    const Answered toCarol = (msgid: 'b', readers: 'carol', isWhisper: true);

    void rename(String from, String to) =>
        drafts.renameChat('home', from, to, fold: (name) => name.toLowerCase());

    for (final (first, second) in [(toAll, toCarol), (toCarol, toAll)]) {
      test('keeps two drafts as private as one, first: $first', () {
        for (final (chat, answered) in [('#new', first), ('#old', second)]) {
          drafts.write(
            'home',
            chat,
            Draft(text: chat, answered: answered),
            isKept: true,
          );
        }
        rename('#old', '#new');
        final draft = drafts.read('home', '#new');
        expect(draft.text, '#new\n#old');
        expect(draft.answered, toCarol);
      });
    }

    for (final (written, there, both) in [
      ('new', 'old', (text: 'old\nnew', later: '')),
      ('/oper ada x', 'old', (text: '/oper ada x', later: 'old')),
      ('new', '/msg carol x', (text: '/msg carol x', later: 'new')),
      ('/msg carol x', '/oper ada x', (text: '/msg carol x', later: '')),
      ('', '/oper ada x', (text: '/oper ada x', later: '')),
    ]) {
      for (final (now, before) in [('#new', '#old'), ('#old', '#new')]) {
        test('joins $written in $now with $there', () {
          drafts
            ..hold('home', before, Draft(text: there))
            ..hold('home', now, Draft(text: written));
          rename('#old', '#new');
          final Draft(:text, :later) = drafts.read('home', '#new');
          expect((text: text, later: later), both);
          expect(drafts.read('home', '#old').isEmpty, isTrue);
        });
      }
    }

    test('reaches the answers in the other chats of the server', () {
      for (final (server, chat) in [('home', '#tea'), ('work', '#tea')]) {
        drafts.write(
          server,
          chat,
          const Draft(text: 'psst', answered: toCarol),
          isKept: true,
        );
      }
      rename('Carol', 'Dave');
      expect(drafts.read('home', '#tea').answered?.readers, 'Dave');
      expect(drafts.read('work', '#tea').answered?.readers, 'carol');
    });

    test('takes a draft off the disk that joins one of an encrypted chat', () {
      drafts
        ..write('home', 'rob', const Draft(text: 'open'), isKept: true)
        ..write('home', 'bob', const Draft(text: 'secret'), isKept: false);
      rename('bob', 'rob');
      expect(drafts.read('home', 'rob').text, 'open\nsecret');
      expect(
        values.of(Setting.draft, server: 'home', chat: 'rob').value.isEmpty,
        isTrue,
      );
    });

    test('in other letters only keeps the draft', () {
      drafts.write('home', '#tea', const Draft(text: 'hi'), isKept: true);
      rename('#tea', '#Tea');
      expect(drafts.read('home', '#tea').text, 'hi');
    });
  });

  test('copies that no draft uses are deleted at the next start', () async {
    final attachment = await drafts.attach(picked('cat.txt'));
    drafts
      ..write(
        'home',
        '#general',
        Draft(attachments: [attachment]),
        isKept: true,
      )
      ..write('home', '#general', const Draft(), isKept: true);
    await values.file.save();
    expect(drafts.fileOf(attachment).existsSync(), isTrue);
    reopen();
    expect(drafts.fileOf(attachment).existsSync(), isFalse);
  });

  test('copies stay when the drafts themselves are damaged', () async {
    final attachment = await drafts.attach(picked('cat.txt'));
    await values.file.save();
    File('${folder.path}/values.json').writeAsStringSync('{');
    reopen();
    expect(values.file.damaged, isNotNull);
    expect(drafts.fileOf(attachment).existsSync(), isTrue);
  });

  test('forgetting a server deletes its copies only', () async {
    Future<File> save(String server) async {
      final copy = await drafts.attach(picked('$server.txt'));
      drafts.write(
        server,
        '#general',
        Draft(text: server, attachments: [copy]),
        isKept: true,
      );
      return drafts.fileOf(copy);
    }

    final home = await save('home');
    final work = await save('work');
    final open = await drafts.attach(picked('open.txt'));
    drafts
      ..write(
        'home',
        'bob',
        Draft(text: 'secret', attachments: [open]),
        isKept: false,
      )
      ..forgetServer('home')
      ..forgetServer('home');
    expect(home.existsSync(), isFalse);
    expect(drafts.fileOf(open).existsSync(), isFalse);
    expect(work.existsSync(), isTrue);
    expect(drafts.read('home', 'bob').isEmpty, isTrue);
    expect(drafts.read('work', '#general').text, 'work');
  });

  test(
    'a draft that comes after its server was forgotten is dropped',
    () async {
      await values.forgetServer('home');
      for (final isKept in [true, false]) {
        drafts.write(
          'home',
          'bob',
          const Draft(text: 'late words'),
          isKept: isKept,
        );
        await values.file.save();
        expect(drafts.read('home', 'bob').isEmpty, isTrue);
        expect(isOnDisk('late words'), isFalse);
      }
    },
  );

  test('nothing outside our own folder is ever deleted', () async {
    final picture = picked('cat.txt');
    final settings = File('${folder.path}/keep.txt')..writeAsStringSync('keep');
    final attachments = [
      picture.path,
      '../keep.txt',
      '../../${picker.uri.pathSegments.reversed.elementAt(1)}/cat.txt',
      '.',
      '',
      'x/../../keep.txt',
    ];
    final other = await drafts.attach(picked('other.txt'));
    for (final isKept in [true, false]) {
      drafts.write(
        'home',
        'bob',
        Draft(attachments: attachments),
        isKept: isKept,
      );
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
