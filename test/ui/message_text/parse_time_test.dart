import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/settings/mention_words.dart';
import 'package:obby_mobile/ui/message_text/code_colors.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

import 'hostile_messages.dart';

const _frame = Duration(milliseconds: 16);

Duration _fastest(void Function(MessageParser parser) work) {
  var fastest = const Duration(days: 1);
  for (var round = 0; round < 8; round++) {
    final parser = MessageParser(
      linkLabel: ChatLink.labelOf,
      names: mentionPattern(['bob'], (text) => text.toLowerCase()),
      fold: (text) => text.toLowerCase(),
    );
    final watch = Stopwatch()..start();
    work(parser);
    if (watch.elapsed < fastest) fastest = watch.elapsed;
  }
  return fastest;
}

void _parseAndColor(MessageParser parser, String text) {
  for (final block in parser.parse(text).blocks) {
    if (block is CodeBlock) colorCode(block.code, block.language);
  }
}

void main() {
  group('a message parses within one frame:', () {
    hostileMessages.forEach((name, text) {
      test(name, () {
        final time = _fastest((parser) => _parseAndColor(parser, text));
        expect(time, lessThan(_frame));
      });
    });
  });

  test('a thousand usual messages parse within ten frames', () {
    const usual = [
      'yeah I think so',
      'bob: did you see https://example.org/news/some-article?id=4 today?',
      '**nope**, it is `git rebase --onto main` and push it to #dev :wave:',
      '\x0304alert\x03 build \x02failed\x02 on main (3 errors)',
      'lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eius',
    ];
    final time = _fastest((parser) {
      for (var i = 0; i < 1000; i++) {
        parser.parse('${usual[i % usual.length]} $i');
      }
    });
    expect(time, lessThan(_frame * 10));
  });
}
