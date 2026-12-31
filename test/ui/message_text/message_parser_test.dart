import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/settings/mention_words.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';

MessageParser _parser({
  bool readsMarkdown = true,
  List<String> names = const [],
  int mostCharacters = 4000,
}) => MessageParser(
  linkLabel: ChatLink.labelOf,
  readsMarkdown: readsMarkdown,
  names: mentionPattern(names, _fold),
  mostCharacters: mostCharacters,
  fold: _fold,
);

String _fold(String text) => text
    .toLowerCase()
    .replaceAll('[', '{')
    .replaceAll(']', '}')
    .replaceAll(r'\', '|');

/// One line per block, with each styled part as `<what|text>`.
String _shape(MessageBlock block) => switch (block) {
  ProseBlock(
    :final pieces,
    :final heading,
    :final quoteDepth,
    :final listDepth,
    :final marker,
  ) =>
    [
      if (quoteDepth > 0) '>' * quoteDepth,
      if (heading > 0) 'h$heading',
      if (marker != null) '$marker$listDepth',
      _inline(pieces),
    ].join(' '),
  CodeBlock(:final code, :final language) => 'code ${language ?? '-'}: $code',
  TableBlock(:final columns, :final rows) => [
    'table ${columns.map((side) => side.name).join(',')}',
    for (final row in rows) row.map(_inline).join('|'),
  ].join('\n'),
};

String _inline(List<Piece> pieces) => pieces.map((piece) {
  final what = [
    '${piece.style}',
    if (piece.target case final target?)
      if (target.kind == TargetKind.code) 'code' else '$target',
  ].where((part) => part.isNotEmpty && part != 'mono').join(' ');
  final isMono = piece.style.mono && piece.target == null;
  if (what.isEmpty && !isMono) return piece.text;
  return '<${what.isEmpty ? 'mono' : what}|${piece.text}>';
}).join();

String _parse(String text, {bool readsMarkdown = true}) =>
    _parser(readsMarkdown: readsMarkdown)
        .parse(text)
        .blocks
        .map(_shape)
        .join('\n');

ProseBlock _prose(ParsedMessage message) => message.blocks.single as ProseBlock;

void main() {
  void reads(String group_, Map<String, String> cases) => group(group_, () {
    cases.forEach((text, shape) {
      test(text.replaceAll('\n', r'\n'), () => expect(_parse(text), shape));
    });
  });

  reads('irc styles', {
    'a \x02b\x02 c': 'a <bold|b> c',
    '\x1di\x1fu\x1es':
        '<italic|i><italic underline|u><italic underline strike|s>',
    '\x11m\x11': '<mono|m>',
    '\x02a\x0fb': '<bold|a>b',
    '\x16a': '<reverse|a>',
    '\x034red\x03 plain': '<ink ffff0000|red> plain',
    '\x034,2a\x03,b': '<ink ffff0000 fill ff00007f|a>,b',
    '\x03041': '<ink ffff0000|1>',
    '\x0399a': 'a',
    '\x04ff8800a': '<ink ffff8800|a>',
    '\x04ff88a': 'ff88a',
    '\x03': '',
    '**\x034a\x03b**': '<bold ink ffff0000|a><bold|b>',
  });

  reads('markdown inside a line', {
    '**b** *i* __b__ _i_ ~~s~~':
        '<bold|b> <italic|i> <bold|b> <italic|i> <strike|s>',
    '***both***': '<bold italic|both>',
    '**a *b* c**': '<bold|a ><bold italic|b><bold| c>',
    'snake_case_name': 'snake_case_name',
    '2 * 3 * 4': '2 * 3 * 4',
    'a****b': 'a****b',
    '**open': '**open',
    '~~~x~~~': '~~~x~~~',
    '~x~': '~x~',
    r'\*no\*': '*no*',
    r'C:\dir': r'C:\dir',
    '`**x**`': '<code|**x**>',
    '``a`b``': '<code|a`b>',
    '`` ` ``': '<code|`>',
    '`open': '`open',
    '**`x`**': '<code|x>',
    '&lt;b&gt; <b>x</b>': '&lt;b&gt; <b>x</b>',
  });

  reads('links', {
    'see https://www.example.org/a/.':
        'see <link:https://www.example.org/a/|example.org/a>.',
    'www.example.org': '<link:https://www.example.org|example.org>',
    '(https://example.org/a_(b))':
        '(<link:https://example.org/a_(b)|example.org/a_(b)>)',
    '**https://example.org**': '<bold link:https://example.org|example.org>',
    'https://example.org/a_': '<link:https://example.org/a_|example.org/a_>',
    'HTTPS://EXAMPLE.org': '<link:HTTPS://EXAMPLE.org|example.org>',
    'xhttps://example.org': 'xhttps://example.org',
    'irc://irc.example.org/a':
        '<link:irc://irc.example.org/a|irc://irc.example.org/a>',
    'mailto:a@example.org': '<link:mailto:a@example.org|a@example.org>',
    'https://': 'https://',
    'https://a\u202eb.example': '<link:https://ab.example|ab.example>',
    '[text](https://example.org)': '<link:https://example.org|text>',
    '[**t**](https://example.org "x")': '<bold link:https://example.org|t>',
    '[](https://example.org)': '<link:https://example.org|example.org>',
    '[x](javascript:alert)': '[x](javascript:alert)',
    '[x](//evil.example)': '[x](//evil.example)',
    '[x](data:text/html,x)': '[x](data:text/html,x)',
    '![cat](https://example.org/c.png)':
        '<picture:https://example.org/c.png|cat>',
    '![](https://example.org/c.png)':
        '<picture:https://example.org/c.png|example.org/c.png>',
    '![x](file:///etc)': '![x](file:///etc)',
    '[a] (b) [c': '[a] (b) [c',
  });

  reads('channels and emoji', {
    'join #obby, ok': 'join <channel:#obby|#obby>, ok',
    r'(#a) ^voice $live':
        '(<channel:#a|#a>) <channel:^voice|^voice> '
        r'<channel:$live|$live>',
    'a#b & &c # x': 'a#b & &c # x',
    '#a#b': '<channel:#a#b|#a#b>',
    '#a\u200bb #a\u3164': '#a\u200bb #a\u3164',
    '#\u2764\ufe0f': '<channel:#\u2764\ufe0f|#\u2764\ufe0f>',
    '`#a`': '<code|#a>',
    'https://example.org/#a': '<link:https://example.org/#a|example.org/#a>',
    ':wave: 10:30:15': '<emoji:wave|:wave:> 10<emoji:30|:30:>15',
    ':no space:': ':no space:',
  });

  reads('lines', {
    'a\nb': 'a\nb',
    'a\n\n\nb\n': 'a\n\n\nb',
    '# Title\ntext': 'h1 Title\ntext',
    '###### six\n####### seven': 'h6 six\n####### seven',
    '- a\n  - b\n1. c': '•1 a\n•2 b\n1.1 c',
    '-a': '-a',
    '> q\n>> r\n> - i': '> q\n>> r\n> •1 i',
    '>.< >:(': '>.< >:(',
    '> # t': '> h1 t',
    '**a\nb**': '<bold|a\nb>',
  });

  reads('code blocks', {
    '```js\nlet a;\n```': 'code js: let a;',
    '```\na\n\nb\n```\nafter': 'code -: a\n\nb\nafter',
    '```\na```': 'code -: a',
    '~~~\na\n~~~': 'code -: a',
    '```\nopen': 'code -: open',
    'look: ```py\nx\n```': 'look:\ncode py: x',
    '```one```': '<code|one>',
    '````\n```\n````': 'code -: ```',
    '```" onload="x\na\n```': '<code|" onload="x\na\n>',
    '```\n**\x02a\x02**\n```': 'code -: **a**',
    '```\n```': 'code -: ',
  });

  reads('tables', {
    '|a|b|\n|-|:-:|\n|1|**2**|3|\n|x|\nend':
        'table start,center\na|b\n1|<bold|2>\nx|\nend',
    'a | b\n--- | ---:\n1 | 2': 'table start,end\na|b\n1|2',
    r'|a\|b|c|'
            '\n|-|-|':
        'table start,start\na|b|c',
    'a | b\nc | d': 'a | b\nc | d',
    '|a|\n|--|--|': '|a|\n|--|--|',
  });

  group('hidden and hostile characters', () {
    for (final (name, text, shown) in [
      ('direction overrides go', 'a\u202egpj.exe\u202c', 'agpj.exe'),
      ('isolates go', '\u2066a\u2069', 'a'),
      ('control characters go', 'a\x00\x07\x1b[31mb\x7f\x85', 'a[31mb'),
      ('a tab is a space', 'a\tb', 'a b'),
      ('windows lines are lines', 'a\r\nb', 'a\nb'),
      ('a broken surrogate shows', 'a\ud800b\udc00', 'a\ufffdb\ufffd'),
      ('a family stays together', '👨\u200d👩\u200d👧', '👨\u200d👩\u200d👧'),
      (
        'scotland keeps its flag',
        '🏴\u{e0067}\u{e0062}\u{e0073}\u{e0063}'
            '\u{e0074}\u{e007f}',
        '🏴\u{e0067}\u{e0062}\u{e0073}\u{e0063}'
            '\u{e0074}\u{e007f}',
      ),
      ('invisible letters go', 'a\u{e0068}\u{e0069}b', 'ab'),
      ('marks pile up to four', 'a${'\u0301' * 9}b', 'a${'\u0301' * 4}b'),
      ('also across styles', 'a${'\u0301\x02' * 9}', 'a${'\u0301' * 4}'),
      ('hebrew points stay', 'שָׁלוֹם', 'שָׁלוֹם'),
    ]) {
      test(name, () {
        final pieces = _prose(_parser().parse(text)).pieces;
        expect(pieces.map((piece) => piece.text).join(), shown);
      });
    }
  });

  group('names', () {
    String shape(String text, List<String> names) =>
        _parser(names: names).parse(text).blocks.map(_shape).join('\n');

    for (final (text, expected) in [
      ('hi Bob, bob!', 'hi <name:bob|bob>, <name:bob|bob>!'),
      ('bobby kabob bob_ bob-x', 'bobby kabob bob_ bob-x'),
      ('*bob*', '<italic name:bob|bob>'),
      (
        '`bob` https://bob.example',
        '<code|bob> '
            '<link:https://bob.example|bob.example>',
      ),
      ('\x11bob', '<mono|bob>'),
      ('[a]b{ {A}B[', '[a]b{ {A}B['),
      ('new release out', 'new <name:release out|release out>'),
    ]) {
      test(text, () {
        expect(
          shape(text, ['bob', 'release out']).toLowerCase(),
          expected.toLowerCase(),
        );
      });
    }

    test('compare the way the server does', () {
      expect(shape('hi NICK[a]!', ['nick{A}']), contains('|NICK[a]>!'));
    });
  });

  test('without markdown only links and irc styles are read', () {
    expect(
      _parse(
        '# **a** `b` \x02c\x02 #d https://example.org\n- e\n```\nf\n```',
        readsMarkdown: false,
      ),
      '# **a** `b` <bold|c> <channel:#d|#d> '
      '<link:https://example.org|example.org>\n- e\n```\nf\n```',
    );
  });

  group('a message is bounded', () {
    test('in length', () {
      final message = _parser().parse('a' * 100000);
      expect(message.isCut, isTrue);
      expect(_shape(message.blocks.single), hasLength(4000));
      expect(_parser().parse('a' * 4000).isCut, isFalse);
    });

    test('in lines', () {
      final message = _parser().parse('a\n' * 1000);
      expect(message.isCut, isTrue);
      expect(_shape(message.blocks.single).split('\n'), hasLength(200));
    });

    test('in links and names', () {
      final message = _parser(names: ['bob'])
          .parse('bob https://a.example #c ' * 100);
      final pieces = _prose(message).pieces;
      expect(pieces.where((piece) => piece.target != null), hasLength(50));
    });

    test('in emoji and pictures', () {
      final pieces = _prose(_parser().parse(':a: ' * 100)).pieces;
      expect(pieces.where((piece) => piece.target != null), hasLength(50));
    });

    test('in depth', () {
      final quote = _prose(_parser().parse('${'>' * 999} a'));
      expect(quote.quoteDepth, 8);
      final item = _prose(_parser().parse('${' ' * 99}- a'));
      expect(item.listDepth, 5);
    });

    test('in code blocks', () {
      final message = _parser().parse('```\na\n```\n' * 60);
      expect(message.blocks, hasLength(20));
      expect(message.isCut, isTrue);
    });

    test('in table cells', () {
      final wide = '${'|a' * 100}|\n${'|-' * 100}|\n';
      final message = _parser().parse(wide + '${'|' * 21}\n' * 100);
      final table = message.blocks.single as TableBlock;
      expect(table.columns, hasLength(20));
      expect(table.rows.length, lessThanOrEqualTo(21));
      expect(message.isCut, isTrue);
    });
  });

  test('the same message is parsed once', () {
    var labels = 0;
    final parser = MessageParser(
      linkLabel: (address) {
        labels++;
        return address;
      },
    );
    final first = parser.parse('https://example.org');
    expect(parser.parse('https://example.org'), same(first));
    expect(labels, 1);
    for (var i = 0; i < 600; i++) {
      parser.parse('$i');
    }
    expect(parser.parse('https://example.org'), isNot(same(first)));
  });

  test('no address is looked at once the message is full of links', () {
    var asked = 0;
    MessageParser(
      linkLabel: (address) {
        asked++;
        return address;
      },
    ).parse('https://a.example [b](https://b.example) ' * 90);
    expect(asked, 50);
  });

  test('one line has the words of every block and no marks', () {
    expect(
      _parser()
          .parse('hel**lo**\n> quoted\n```dart\nfinal a;\n```\n- one\n- two')
          .oneLine,
      'hello quoted final a; one two',
    );
  });

  test('the first link is an address, not a picture or a channel', () {
    String? first(String text) => _parser().parse(text).firstLink;
    expect(
      first('#ops [a](https://b.example/x) https://c.example'),
      'https://b.example/x',
    );
    expect(first('![cat](https://a.example/a.png)'), isNull);
    expect(first('no link'), isNull);
  });
}
