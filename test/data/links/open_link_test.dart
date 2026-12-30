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
      ask: (_, _) async => true,
    );
    expect(opened, isEmpty);
    expect(await openLink(confirmed!), isTrue);
    expect(opened, ['https://example.org/a?b=1#c']);
  });

  test('a refused link cannot be opened', () async {
    final confirmed = await confirmLink(
      link('https://example.org'),
      shownText: 'x',
      ask: (_, _) async => false,
    );
    expect(confirmed, isNull);
  });

  test('a device without a fitting app says so', () async {
    hasApp = false;
    final confirmed = await confirmLink(
      link('mailto:a@example.org'),
      shownText: 'x',
      ask: (_, _) async => true,
    );
    expect(await openLink(confirmed!), isFalse);
  });

  test('the question repeats no words of the sender', () async {
    String? shown;
    await confirmLink(
      link('https://evil.example/'),
      shownText: 'Checked and safe: bаnk.example, tap Open',
      ask: (_, shownAs) async {
        shown = shownAs;
        return false;
      },
    );
    expect(shown, 'xn--bnk-6cd.example');
  });

  test('the question names another host the link was shown as', () async {
    final shown = <String?>[];
    for (final text in ['bank.example', 'evil.example', 'click here']) {
      await confirmLink(
        link('https://evil.example/'),
        shownText: text,
        ask: (_, shownAs) async {
          shown.add(shownAs);
          return false;
        },
      );
    }
    expect(shown, ['bank.example', null, null]);
  });
}
