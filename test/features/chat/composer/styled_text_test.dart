import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';

StyledText _read(String raw) {
  final text = StyledText()..readRaw(raw);
  addTearDown(text.dispose);
  return text;
}

extension on StyledText {
  void select(int start, int end) =>
      selection = TextSelection(baseOffset: start, extentOffset: end);

  /// What a keyboard does: it only reports the whole new text.
  void type(String added) => value = value.replaced(selection, added);
}

void main() {
  test('keeps the text and its styles', () {
    for (final raw in [
      'plain 😀',
      '\x02bold\x0f and \x1d\x1fboth\x0f',
      '\x0304red\x0f \x0312\x02blue\x0f',
      '\x02one\x0f\n\x02two\x0f',
      '\x1e\x11😀\x0f😀',
    ]) {
      final text = _read(raw);
      expect(text.raw(), raw);
      expect(text.text, withoutCodes(raw));
    }
  });

  test('starts a new line plain, which can be a message of its own', () {
    final text = _read('one\ntwo')
      ..select(0, 7)
      ..toggle(.bold);
    expect(text.raw(), '\x02one\x0f\n\x02two\x0f');
  });

  test('does not take a digit or a comma of the text for a colour', () {
    for (final shown in ['5', ',5', ',05x']) {
      final text = _read(shown)
        ..select(0, shown.length)
        ..ink = const Color(0xffff0000);
      expect(text.raw(), startsWith('\x0304'));
      final again = _read(text.raw())..select(0, shown.length);
      expect(again.text, shown);
      expect(again.ink, const Color(0xffff0000));
    }
  });

  test('turns a style on for the whole selection, then off', () {
    final text = _read('\x02one\x0f two')
      ..select(0, 7)
      ..toggle(.bold);
    expect(text.raw(), '\x02one two\x0f');
    text.toggle(.bold);
    expect(text.raw(), 'one two');
  });

  group('typing', () {
    test('goes on with a style until the word ends', () {
      final text = _read('\x02bold\x0f')
        ..type('er')
        ..type(' ')
        ..type('than');
      expect(text.raw(), '\x02bolder\x0f than');
    });

    test('inside a style keeps it', () {
      final text = _read('\x02one two\x0f')
        ..select(3, 3)
        ..type(' and');
      expect(text.raw(), '\x02one and two\x0f');
    });

    test('next to a style leaves it', () {
      final text = _read('\x02aa\x0f aa')
        ..select(3, 3)
        ..type('a');
      expect(text.raw(), '\x02aa\x0f aaa');
    });

    test('follows a style that was turned on for it', () {
      final text = _read('so ')
        ..toggle(.italic)
        ..type('v')
        ..type('ery ')
        ..type('nice')
        ..toggle(.italic)
        ..type(' day');
      expect(text.raw(), 'so \x1dvery nice\x0f day');
    });

    test('over a word keeps its style', () {
      final text = _read('a \x02teh\x0f cat')
        ..select(2, 5)
        ..type('the');
      expect(text.raw(), 'a \x02the\x0f cat');
    });

    test('after the text was cleared is plain', () {
      final text = _read('\x02bold\x0f')
        ..clear()
        ..type('new');
      expect(text.raw(), 'new');
    });

    test('beside a similar emoji never cuts one in half', () {
      final text = _read('\x02😀\x0f')
        ..type(' 😁')
        ..select(0, 0)
        ..type('😂');
      expect(text.raw().runes, isNot(contains(0xfffd)));
      expect(withoutCodes(text.raw()), '😂😀 😁');
    });
  });
}
