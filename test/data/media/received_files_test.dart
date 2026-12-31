import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/received_files.dart';

void main() {
  test('reads what the system part of the app hands over', () async {
    final events = StreamController<Object?>();
    final shared = <Shared>[];
    readShared(events.stream).listen(shared.add);
    events
      ..add({'id': 1, 'text': 'a' * 30000})
      ..add({'id': 2, 'text': null})
      ..add({
        'id': 2,
        'files': [
          {'path': '/received/3', 'name': 'b.txt'},
        ],
        'isComplete': true,
      })
      ..add({
        'id': 1,
        'files': [
          {'path': '/received/1', 'name': '../../secrets.json'},
          {'path': '/received/2', 'name': null},
        ],
        'isComplete': false,
      });
    await pumpEventQueue();
    final [first, second] = shared;
    expect(first.text, hasLength(20000));
    expect(second.text, '');
    final (:files, :isComplete) = await first.files;
    expect(files.map((it) => it.file.path), ['/received/1', '/received/2']);
    expect(files.map((it) => it.name), ['../../secrets.json', null]);
    expect(isComplete, isFalse);
    expect((await second.files).files.single.name, 'b.txt');
  });

  test('one that is complete at once needs no second event', () async {
    final shared = await readShared(
      Stream<Object?>.value({
        'text': 'look',
        'files': <Object>[],
        'isComplete': true,
      }),
    ).first;
    expect(shared.text, 'look');
    final (:files, :isComplete) = await shared.files;
    expect(files, isEmpty);
    expect(isComplete, isTrue);
  });
}
