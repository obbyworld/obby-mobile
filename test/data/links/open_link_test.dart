import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/open_link.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final opened = <Object?>[];
  var hasApp = true;

  setUp(() {
    opened.clear();
    hasApp = true;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (!hasApp) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
      opened.add((call.arguments as Map)['url']);
      return true;
    });
  });

  ExternalLink link(String address) => ChatLink.parse(address)! as ExternalLink;

  test('a link opens in another app once the reader agrees', () async {
    final confirmed = await confirmLink(
      link('https://example.org/a?b=1#c'),
      shownText: 'https://example.org/a?b=1#c',
      ask: (_) async => true,
    );
    expect(opened, isEmpty);
    expect(await openLink(confirmed!), isTrue);
    expect(opened, ['https://example.org/a?b=1#c']);
  });

  test('a refused link cannot be opened', () async {
    final confirmed = await confirmLink(
      link('https://example.org'),
      shownText: 'x',
      ask: (_) async => false,
    );
    expect(confirmed, isNull);
  });

  test('a device without a fitting app says so', () async {
    hasApp = false;
    final confirmed = await confirmLink(
      link('mailto:a@example.org'),
      shownText: 'x',
      ask: (_) async => true,
    );
    expect(await openLink(confirmed!), isFalse);
  });

  test('the question names everything odd about the address', () async {
    final questions = <LinkQuestion>[];
    Future<void> tap(String address, String text) => confirmLink(
      link(address),
      shownText: text,
      ask: (question) async {
        questions.add(question);
        return false;
      },
    );
    await tap('http://bank.example@evil.example/', 'bank.example');
    await tap('https://evil.example/', 'evil.example');
    await tap('https://xn--pple-43d.com/', 'https://xn--pple-43d.com/');

    expect(
      questions.map(
        (q) => (q.host, q.shownAs, q.hasLogin, q.isPlaintext, q.isLookalike),
      ),
      [
        ('evil.example', 'bank.example', true, true, false),
        ('evil.example', null, false, false, false),
        ('xn--pple-43d.com', null, false, false, true),
      ],
    );
  });
}
