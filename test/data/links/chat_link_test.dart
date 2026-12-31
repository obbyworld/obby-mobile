import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/net/media_format.dart';

ExternalLink _external(String text) => ChatLink.parse(text)! as ExternalLink;

void main() {
  group('an address stays plain text', () {
    for (final text in [
      '//host/x',
      'https:host',
      'https:/host',
      'https:///host',
      r'https:\\host',
      r'https://good.example\@evil.example/',
      'https://good.example\t.evil.example/',
      'https://host/a b',
      'https://a..b/',
      'https://evil%00.example/',
      'https://%ff.example/',
      'https://a%2fb.example/',
      'https://ｅvil.example/',
      'https://a。example/',
      'https://[fe80::1%25en0]/',
      'https://evil.example:0/',
      'https://evil.example:99999/',
      'javascript:alert(1)',
      'JavaScript:alert(1)',
      'java&#115;cript:alert(1)',
      'data:text/html,x',
      'file:///etc/passwd',
      r'\\host\share',
      'intent://x#Intent;scheme=http;end',
      'content://x/y',
      'tel:123',
      'sms:123',
      'ftp://host/x',
      'xmpp:a@b.example',
      'view-source:https://host/',
      'mailto:nobody',
      'mailto:a@b.example?attach=/etc/passwd',
      'mailto:%ff@b.example',
      'mailto:a@b.example?cc=c@d.example',
      'mailto:a@b.example?bcc=c@d.example',
      'https://host/${'a' * 5000}',
      '',
    ]) {
      final shown = text.length > 60 ? '${text.substring(0, 60)}…' : text;
      test(revealHidden(shown), () => expect(ChatLink.parse(text), isNull));
    }
  });

  group('the host is the one that is contacted', () {
    for (final (text, host) in [
      ('https://Evil.EXAMPLE/a', 'evil.example'),
      (' httpS://evil.example', 'evil.example'),
      ('https://evil.example./', 'evil.example'),
      ('https://%65vil.example/', 'evil.example'),
      ('https://user:pw@evil.example/', 'evil.example'),
      ('https://good.example@evil.example/', 'evil.example'),
      ('https://evil.example:8443/', 'evil.example:8443'),
      ('https://[::1]/', '[::1]'),
      ('https://[::1]:8443/', '[::1]:8443'),
      ('https://еxample.com/', 'xn--xample-2of.com'),
      ('https://münchen.example/', 'xn--mnchen-3ya.example'),
      ('https://例え.テスト/', 'xn--r8jz45g.xn--zckzah'),
      ('https://xn--mnchen-3ya.example/', 'xn--mnchen-3ya.example'),
      ('mailto:someone@evil.example', 'someone@evil.example'),
      ('ircs://irc.example:6697/#chat', 'irc.example'),
    ]) {
      test(text, () => expect(ChatLink.parse(text)!.host, host));
    }
  });

  group('an IRC link', () {
    ServerLink server(String text) => ChatLink.parse(text)! as ServerLink;

    for (final (text, channels) in [
      ('ircs://host/#tea,#design', ['#tea', '#design']),
      ('ircs://host/%23tea', ['#tea']),
      ('ircs://host#tea', ['#tea']),
      ('ircs://host/##tea', ['##tea']),
      ('ircs://host/#tea?key=open#more', ['#tea']),
      ('ircs://host/#tea,#tea', ['#tea']),
      ('ircs://host/#caf%C3%A9', ['#café']),
      ('ircs://host/tea', ['#tea']),
      (r'ircs://host/%5Etea,$stage', ['^tea', r'$stage']),
      ('ircs://host/tea,&local,needkey', ['#tea', '&local']),
      ('ircs://host/#a%2Cb,#c%20d,#e%0D%0AQUIT,#f%2523', ['#f%23']),
      ('ircs://host/#${'a' * 64},#b', ['#b']),
      ('ircs://host/', <String>[]),
      ('ircs://host', <String>[]),
    ]) {
      test('$text names $channels', () {
        expect(server(text).channels, channels);
      });
    }

    test('names ten channels at most', () {
      final many = [for (var i = 0; i < 20; i++) '#c$i'];
      expect(server('ircs://host/${many.join(',')}').channels, many.take(10));
    });

    test('names a nick that a server can take, or none', () {
      expect(server('ircs://maya@host/').nick, 'maya');
      expect(server('ircs://maya:secret@host/').nick, 'maya');
      expect(server('ircs://host/#tea?nick=maya').nick, 'maya');
      expect(server('ircs://ma%20ya@host/').nick, isEmpty);
      expect(server('ircs://${'m' * 65}@host/').nick, isEmpty);
      expect(server('ircs://host/').nick, isEmpty);
    });

    test('says when it holds a password', () {
      for (final text in [
        'ircs://maya:secret@host/',
        'ircs://:secret@host/',
        'ircs://host/?password=secret',
        'ircs://host/#tea?pass=secret',
        'ircs://host/#tea?key=secret',
      ]) {
        expect(server(text).hasPassword, isTrue, reason: text);
      }
      expect(server('ircs://maya@host/#tea?nick=x').hasPassword, isFalse);
    });

    test('we make ourselves leads back to the channel', () {
      ServerLink? link(String channel, {String host = 'irc.example'}) =>
          ServerLink.to(channel, host: host, port: 6697, isSecure: true);
      for (final channel in [
        '#tea',
        '&local',
        '^tea',
        '#a/b?c',
        '#café',
        '#50%',
      ]) {
        final made = server(link(channel)!.address);
        expect(made.channels, [channel]);
        expect(
          (made.host, made.port, made.isSecure),
          ('irc.example', 6697, true),
        );
      }
      expect(server(link('#tea', host: '::1')!.address).host, '::1');
      expect(link('maya'), isNull);
      expect(link('#tea', host: ''), isNull);
    });
  });

  test('the address is what the confirmation shows and what opens', () {
    expect(
      ChatLink.parse('https://host/files/\u202egpj.exe')!.address,
      'https://host/files/%E2%80%AEgpj.exe',
    );
    expect(
      ChatLink.parse('https://еxample.com/a')!.address,
      'https://xn--xample-2of.com/a',
    );
  });

  test('parsing an address again changes nothing', () {
    const pieces = [
      'https://', 'irc://', 'mailto:', 'a', 'b.example', '%', '%20', '%ff',
      '@', ':', '8', '/', '?', '#', '=', 'é', '例', '\u202e', '\u200d', '[',
      ']', '.', '..', '-', '_', '&', "'", '"', '<', ';', '\u{1f600}', //
    ];
    final random = Random(1);
    var links = 0;
    for (var round = 0; round < 20000; round++) {
      final text = [
        pieces[random.nextInt(3)],
        for (var i = random.nextInt(8); i >= 0; i--)
          pieces[3 + random.nextInt(pieces.length - 3)],
      ].join();
      final link = ChatLink.parse(text);
      if (link == null) continue;
      links++;
      expect(link.address, matches(RegExp(r'^[\x21-\x7e]+$')), reason: text);
      expect(ChatLink.parse(link.address)?.address, link.address, reason: text);
      expect(revealHidden(link.label), link.label, reason: text);
    }
    expect(links, greaterThan(1000));
  });

  group('the label is short and hides nothing', () {
    for (final (text, label) in [
      ('https://www.example.org/a/b/', 'example.org/a/b'),
      ('http://example.org/?q=1', 'example.org/?q=1'),
      ('http://host/\u202egpj.exe', 'host/%E2%80%AEgpj.exe'),
      ('https://host/a\u200bb', 'host/a%E2%80%8Bb'),
      ('https://ja.example/wiki/日本語', 'ja.example/wiki/日本語'),
      ('https://еxample.com/', 'xn--xample-2of.com'),
      ('https://good.example@evil.example/', 'good.example@evil.example'),
      ('https://Evil.example:8443/x', 'evil.example:8443/x'),
      ('ircs://irc.example/#chat', 'ircs://irc.example/#chat'),
      ('mailto:a@b.example?subject=x', 'a@b.example'),
    ]) {
      test(revealHidden(text), () => expect(ChatLink.labelOf(text), label));
    }
  });

  test('a login, a lookalike name and plain http are each told apart', () {
    expect(_external('https://a@host/').hasLogin, isTrue);
    expect(_external('https://host/').hasLogin, isFalse);
    expect(_external('https://еxample.com/').isLookalike, isTrue);
    expect(_external('https://xn--xample-2of.com/').isLookalike, isTrue);
    expect(_external('https://example.com/').isLookalike, isFalse);
    expect(_external('HTTP://host/').isPlaintext, isTrue);
    expect(_external('https://host/').isPlaintext, isFalse);
  });

  group('text that names a host', () {
    final link = _external('https://evil.example/login');
    for (final (text, claims) in [
      ('good.example', true),
      ('https://good.example/login', true),
      ('go to good.example now', true),
      ('good。example', true),
      ('g\u200bood.example', true),
      ('evil.example/login', false),
      ('www.evil.example', false),
      ('click here', false),
      ('evil.example/login.php', false),
      ('evil.example, not good.example', true),
      ('v1.2', false),
      ('日本', false),
      ('bаnk.example', true),
      ('bаnk.example%20', true),
    ]) {
      test('${revealHidden(text)} is ${claims ? 'another' : 'no other'}', () {
        expect(claimedHost(text, link), claims ? isNotNull : isNull);
      });
    }
  });

  for (final (name, kind) in [
    ('a.PNG', MediaKind.image),
    ('a.mp4', MediaKind.video),
    ('screen-recording-2026.webm', MediaKind.video),
    ('voice-message-2026.webm', MediaKind.audio),
    ('voice-message.png', MediaKind.image),
    ('a.opus', MediaKind.audio),
    ('a.m3u8', null),
    ('a.svg', null),
    ('mp4.txt', null),
  ]) {
    test('$name says it is ${kind?.name}', () {
      final link = ChatLink.parse('https://example.org/$name')! as WebLink;
      expect(link.namedKind, kind);
    });
  }

  group('hidden characters', () {
    const characters = [
      0x00, 0x1f, 0x7f, 0x9f, 0x61c, 0x200b, 0x200d, 0x200f, 0x2028, 0x202a,
      0x202e, 0x2060, 0x2066, 0x2069, 0xfeff, 0xad, 0x3164, 0xe0001, 0xe007f, //
    ];
    for (final code in characters) {
      test('U+${code.toRadixString(16)} is revealed or removed', () {
        final text = 'a${String.fromCharCode(code)}b';
        expect(revealHidden(text), matches(RegExp(r'^a(%[0-9A-F]{2})+b$')));
        expect(removeHidden(text), 'ab');
      });
    }

    test('an emoji made of several keeps its joiners', () {
      const family = '\u{1f468}\u200d\u{1f469}\u200d\u{1f467}';
      const pirate = '\u{1f3f4}\u200d\u2620\ufe0f';
      expect(removeHidden('a $family $pirate'), 'a $family $pirate');
      expect(removeHidden('a\u200d$family'), 'a$family');
    });

    test('a Persian name keeps the joiner that people can see', () {
      const name = '\u0639\u0644\u06cc\u200c\u0631\u0636\u0627';
      expect(shownName(name), name);
    });

    test('a joiner that nobody can see is marked', () {
      expect(shownName('ob\u200cby'), 'ob\ufffdby');
      expect(shownName('\u0631\u200c\u0636\u0627'), '\u0631\ufffd\u0636\u0627');
    });
  });
}
