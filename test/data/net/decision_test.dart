import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';

const _fileHost = 'https://files.example.test:8443';
const _emptyPicture = 'data:image/png;base64,';

GateContext _at(
  MediaLevel level, {
  String? typedHost,
  List<String> trustedOrigins = const ['$_fileHost/upload'],
  bool allowsLoopback = false,
}) => GateContext(
  server: 'net',
  level: level,
  trustedOrigins: trustedOrigins,
  typedHost: typedHost,
  allowsLoopback: allowsLoopback,
);

String _decided(String address, MediaUse use, GateContext context) =>
    switch (ChatLink.parse(address)) {
      null => 'text',
      final link => _name(decide(link, use, context)),
    };

String _name(GateDecision decision) => switch (decision) {
  LoadIt() => 'load',
  LoadOnTap() => 'tap',
  ShowLink(:final reason) => reason.name,
};

void main() {
  const trusted = '$_fileHost/a.png';
  const provider = 'https://i.imgur.com/a.png';
  const other = 'https://evil.example/a.png';

  group('what loads at off, safe, trusted sources and external', () {
    const lv = 'level';
    for (final (uses, address, expected) in [
      (
        [MediaUse.media, MediaUse.avatar],
        trusted,
        [lv, 'load', 'load', 'load'],
      ),
      ([MediaUse.media, MediaUse.avatar], provider, [lv, lv, 'load', 'load']),
      ([MediaUse.media, MediaUse.avatar], other, [lv, lv, lv, 'load']),
      for (final (address, atSafe) in [
        (trusted, 'load'),
        (provider, lv),
        (other, lv),
      ])
        (
          [
            MediaUse.emojiPack,
            MediaUse.emojiImage,
            MediaUse.thumbnail,
            MediaUse.previewImage,
          ],
          address,
          [lv, atSafe, atSafe, 'load'],
        ),
      ([MediaUse.embed], 'https://youtu.be/x', [lv, lv, 'tap', 'tap']),
      (
        [MediaUse.map],
        'https://www.openstreetmap.org/?mlat=1.5&mlon=-2#map=5/1/2',
        [lv, lv, 'load', 'load'],
      ),
      (
        [MediaUse.media],
        'https://tile.openstreetmap.org/1/2/3.png',
        [lv, lv, 'load', 'load'],
      ),
    ]) {
      for (final use in uses) {
        test('${use.name} from $address', () {
          expect([
            for (final level in MediaLevel.values)
              _decided(address, use, _at(level)),
          ], expected);
        });
      }
    }
  });

  group('only a page with something to play becomes a player', () {
    for (final (address, plays) in [
      ('https://www.youtube.com/watch?v=abc', true),
      ('https://m.youtube.com/watch?v=abc', true),
      ('https://youtube.com/watch?v=', false),
      ('https://youtube.com/watch?v=%ff', false),
      ('https://youtube.com/shorts/abc', true),
      ('https://youtube.com/live/abc', true),
      ('https://youtube.com/@channel', false),
      ('https://youtu.be/abc', true),
      ('https://youtu.be/', false),
      ('https://vimeo.com/123', true),
      ('https://vimeo.com/channels/x', false),
      ('https://soundcloud.com/artist/track', true),
      ('https://soundcloud.com/artist', false),
      ('https://open.spotify.com/track/x', true),
      ('https://notyoutube.com/watch?v=abc', false),
      ('https://youtube.com.evil.example/watch?v=abc', false),
      ('https://imgur.com/a', false),
    ]) {
      test(address, () {
        expect(
          _decided(address, MediaUse.embed, _at(MediaLevel.external)),
          plays ? 'tap' : 'notPlayable',
        );
      });
    }

    for (final (query, shows) in [
      ('mlat=1&mlon=2', true),
      ('mlat=1', false),
      ('mlat=NaN&mlon=2', false),
      ('mlat=Infinity&mlon=2', false),
      ('mlat=x&mlon=2', false),
    ]) {
      test('a map at $query', () {
        expect(
          _decided(
            'https://openstreetmap.org/?$query',
            MediaUse.map,
            _at(MediaLevel.trustedSources),
          ),
          shows ? 'load' : 'notPlayable',
        );
      });
    }
  });

  group('no level loads', () {
    for (final address in [
      'http://evil.example/a.png',
      'https://user@evil.example/a.png',
      'https://evil.example:8443/a.png',
      'https://localhost/a.png',
      'https://intranet/a.png',
      'https://printer.local/a.png',
      'https://db.internal/a.png',
      'https://x.onion/a.png',
      'https://router.home.arpa/a.png',
      'https://127.0.0.1/a.png',
      'https://93.184.216.34/a.png',
      'https://[2606:4700::1111]/a.png',
      'https://127.1/a.png',
      'https://0x7f.0.0.1/a.png',
      'https://2130706433/a.png',
      'https://a.0x7f/a.png',
      'mailto:a@evil.example',
      'irc://irc.example/#chat',
    ]) {
      test(address, () {
        expect(
          _decided(address, MediaUse.media, _at(MediaLevel.external)),
          'unsafeAddress',
        );
        expect(
          _name(
            allowOnce(
              ChatLink.parse(address)!,
              MediaUse.media,
              _at(MediaLevel.external),
            ),
          ),
          'unsafeAddress',
        );
      });
    }
  });

  group('a file host is trusted', () {
    for (final (advertised, address, expected) in [
      ('https://f.example/upload', 'https://f.example/x', 'load'),
      ('HTTPS://F.example./', 'https://f.example/x', 'load'),
      ('https://f.example', 'https://f.example:8443/x', 'unsafeAddress'),
      ('https://f.example', 'https://sub.f.example/x', 'level'),
      ('https://f.example', 'https://f.example.evil.example/x', 'level'),
      ('https://f.example', 'https://f.example@evil.example/', 'unsafeAddress'),
      ('http://f.example', 'http://f.example/x', 'unsafeAddress'),
      ('http://f.example', 'https://f.example/x', 'level'),
      ('https://user@f.example', 'https://f.example/x', 'level'),
      ('javascript:x', 'https://f.example/x', 'level'),
      ('https://192.168.1.1', 'https://192.168.1.1/x', 'unsafeAddress'),
      ('https://93.184.216.34', 'https://93.184.216.34/x', 'unsafeAddress'),
    ]) {
      test('as $advertised, and $address is $expected', () {
        expect(
          _decided(
            address,
            MediaUse.media,
            _at(MediaLevel.safe, trustedOrigins: [advertised]),
          ),
          expected,
        );
      });
    }
  });

  test('the address the reader typed as the server may be private', () {
    final context = _at(
      MediaLevel.safe,
      trustedOrigins: ['https://192.168.1.5:8443', 'https://192.168.1.6'],
      typedHost: '192.168.1.5',
    );
    expect(
      _decided('https://192.168.1.5:8443/x', MediaUse.media, context),
      'load',
    );
    expect(
      _decided('https://192.168.1.6/x', MediaUse.media, context),
      'unsafeAddress',
    );
  });

  test('plain http is for a file host on this device in development', () {
    const address = 'http://127.0.0.1:8080/x';
    String decided({required bool allowsLoopback, required bool isFileHost}) =>
        _decided(
          address,
          MediaUse.media,
          _at(
            MediaLevel.external,
            allowsLoopback: allowsLoopback,
            trustedOrigins: [if (isFileHost) address],
          ),
        );
    expect(decided(allowsLoopback: true, isFileHost: true), 'load');
    expect(decided(allowsLoopback: true, isFileHost: false), 'unsafeAddress');
    expect(decided(allowsLoopback: false, isFileHost: true), 'unsafeAddress');
  });

  test('a tap allows one address at any level', () {
    final off = _at(MediaLevel.off);
    final link = ChatLink.parse(other)!;
    expect(_name(allowOnce(link, MediaUse.media, off)), 'load');
    expect(_name(decide(link, MediaUse.media, off)), 'level');
  });

  group('an emoji image is decided on its own', () {
    TrustedUrl pack(GateContext context) => (allowOnce(
      ChatLink.parse('$_fileHost/packs/emoji.json')!,
      MediaUse.emojiPack,
      context,
    ) as LoadIt).url;

    for (final (reference, level, expected) in [
      ('smile.png', MediaLevel.safe, 'load'),
      ('/img/smile.png', MediaLevel.safe, 'load'),
      ('$_fileHost/smile.png', MediaLevel.safe, 'load'),
      ('https://evil.example/a.png', MediaLevel.safe, 'level'),
      ('https://evil.example/a.png', MediaLevel.trustedSources, 'level'),
      ('https://evil.example/a.png', MediaLevel.external, 'load'),
      ('//evil.example/a.png', MediaLevel.safe, 'level'),
      ('http://evil.example/a.png', MediaLevel.external, 'unsafeAddress'),
      ('smile.png', MediaLevel.off, 'level'),
      (_emptyPicture, MediaLevel.off, 'load'),
      ('data:text/html,x', MediaLevel.external, 'unsafeAddress'),
      ('javascript:x', MediaLevel.external, 'unsafeAddress'),
      ('http://[', MediaLevel.external, 'unsafeAddress'),
    ]) {
      test('$reference at ${level.name}', () {
        final context = _at(level);
        expect(
          _name(decideEmojiImage(reference, pack(context), context)),
          expected,
        );
      });
    }
  });

  test('a trusted address does not print what it holds', () {
    final decision = decide(
      ChatLink.parse('$trusted?token=secret')!,
      MediaUse.media,
      _at(MediaLevel.safe),
    );
    expect('${(decision as LoadIt).url}', 'TrustedUrl(media)');
  });
}
