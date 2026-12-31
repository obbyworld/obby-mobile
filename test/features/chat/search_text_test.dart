import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/features/chat/search/search_text.dart';

void main() {
  const network = (address: 'a.example:6697', login: '', bouncerNetwork: '');
  const tea = (network: network, target: '#tea');
  const coffee = (network: network, target: '#coffee');
  HistorySearch? read(String typed) => searchOf(
    typed,
    chat: tea,
    chatNamed: (name) => name == 'coffee' ? coffee : null,
  );

  test('filters and words come in any order', () {
    final search = read(
      'big from:iris Has:LINK news mentions:@theo in:coffee '
      'after:2026-02-01 before:2026-03-01',
    )!;
    expect(search.text, 'big news');
    expect(search.from, 'iris');
    expect(search.mentions, 'theo');
    expect(search.hasLink, isTrue);
    expect(search.chat, coffee);
    expect(search.fromMs, DateTime(2026, 2).millisecondsSinceEpoch);
    expect(search.beforeMs, DateTime(2026, 3).millisecondsSinceEpoch);
    expect(read('mentions:me')!.aboutMe, AboutMe.all);
  });

  test('what makes no sense is a word, what is half typed is nothing', () {
    expect(read('after:2026-02-30')!.text, 'after:2026-02-30');
    expect(read('has:cats 12:30')!.text, 'has:cats 12:30');
    expect(read('  from: '), isNull);
    expect(read(''), isNull);
    final search = read('news in:cof')!;
    expect((search.text, search.chat), ('news', tea));
  });

  test('the words are found with any sign in them', () {
    Iterable<String?> found(String text, String words) =>
        matchesIn(text, HistorySearch(text: words)).map((match) => match[0]);
    expect(found('Red and RED-HOT', 'red red-hot'), ['Red', 'RED-HOT']);
    const signs = r'a-b (c) #d /e\ {f} [g] ^h$ i|j k&l ~m "n" 1.2 <3';
    expect(found(signs, signs).join(' '), signs);
    expect(found('anything', ''), isEmpty);
  });
}
