import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/settings/slashes.dart';

void main() {
  test('a message comes out as it was, and is never a command', () {
    for (final message in [
      'words',
      '/etc/hosts',
      '//comment',
      ' /x',
      '\n/raw QUIT',
      '\x02/raw QUIT\x02',
      '\x0304/\x02/x',
      '/\x02/x',
      'words /x',
      '/',
      '',
    ]) {
      final typed = typedAs(message);
      expect(isCommand(typed), isFalse, reason: message);
      expect(messageOf(typed), message);
    }
  });

  test('only one slash starts a command', () {
    for (final typed in ['/x', ' /x', '\x02/x', '/ /x']) {
      expect(isCommand(typed), isTrue, reason: typed);
      expect(messageOf(typed), typed);
    }
    expect(isCommand('/\x02/x'), isFalse);
  });
}
