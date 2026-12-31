import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/received_files.dart';

void main() {
  test('reads what the system part of the app hands over', () {
    final (:files, :text, :isComplete) = readShared({
      'files': [
        {'path': '/received/1', 'name': '../../secrets.json'},
        {'path': '/received/2', 'name': null},
      ],
      'text': 'a' * 30000,
      'isComplete': false,
    });
    expect(files.map((it) => it.file.path), ['/received/1', '/received/2']);
    expect(files.map((it) => it.name), ['../../secrets.json', null]);
    expect(text, hasLength(20000));
    expect(isComplete, isFalse);
  });

  test('a file can come without a text', () {
    expect(readShared({'files': <Object>[], 'isComplete': true}).text, '');
  });
}
