import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/encryption_limits.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/data/net/network_guard.dart';
import 'package:obby_mobile/data/net/webm_sound.dart';

import '../../../tool/leak_chat/canary.dart';
import 'sample_files.dart';

const _files = 'https://files.example.test';
const _quick = GateTimes(
  connect: Duration(milliseconds: 800),
  firstByte: Duration(milliseconds: 300),
  silence: Duration(milliseconds: 300),
  image: Duration(seconds: 2),
  passingFailure: Duration(milliseconds: 200),
);

void main() {
  late Canary canary;
  late Directory folder;
  late Gate gate;

  Gate newGate({GateTimes times = const GateTimes(), int? mostCachedBytes}) =>
      Gate(
        cacheDirectory: folder,
        network: canary.network,
        times: times,
        mostCachedBytes: mostCachedBytes ?? 1 << 20,
      );

  setUpAll(() async => canary = await Canary.start());
  tearDownAll(() => canary.stop());

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gate');
    canary
      ..forget()
      ..resolve = ((_) => [InternetAddress('93.184.216.34')])
      ..answer = (request) => request.response.add(onePixelPng);
    gate = newGate();
  });
  tearDown(() async {
    gate.close();
    await folder.delete(recursive: true);
  });

  GateContext at(MediaLevel level, {String server = 'net', String? typed}) =>
      GateContext(
        server: server,
        level: level,
        typedHost: typed,
        trustedOrigins: [_files, 'https://$typed', canary.plainOrigin],
      );

  TrustedUrl trusted(
    String address, {
    MediaUse use = MediaUse.media,
    GateContext? context,
    EncryptedFile? file,
  }) => (decide(
    ChatLink.parse(address)!,
    use,
    context ?? at(MediaLevel.safe),
    file: file,
  ) as LoadIt).url;

  TrustedUrl tapped(String address) => (allowOnce(
    ChatLink.parse(address)!,
    MediaUse.media,
    at(MediaLevel.off),
  ) as LoadIt).url;

  Future<GateFailure?> failureOf(TrustedUrl url) async {
    try {
      await gate.fetch(url);
      return null;
    } on GateException catch (error) {
      return error.failure;
    }
  }

  void redirect(HttpRequest request, String target, [int status = 302]) =>
      request.response
        ..statusCode = status
        ..headers.set('location', target);

  test('a fetch gives a local file and no address', () async {
    final fetched = await gate.fetch(trusted('$_files/a.png'));
    expect(fetched.format, MediaFormat.png);
    expect(await fetched.readBytes(), onePixelPng);
    expect(fetched.file.path, isNot(contains('example')));
  });

  test('the request says nothing about the app or the reader', () async {
    await gate.fetch(trusted('$_files/a.png?x=1#part'));
    final (:host, :path, :headers) = canary.requests.single;
    expect((host, path), ('files.example.test', '/a.png?x=1'));
    final sent = <String, String>{};
    headers.forEach((name, values) => sent[name] = values.join(','));
    expect(sent, {
      'host': 'files.example.test',
      'user-agent': 'Mozilla/5.0',
      'accept': '*/*',
      'accept-encoding': 'identity',
    });
  });

  group('the host is checked once and that address is used', () {
    test('a second lookup cannot swap in a private address', () async {
      var lookups = 0;
      canary.resolve = (_) => [
        InternetAddress(lookups++ == 0 ? '93.184.216.34' : '127.0.0.1'),
      ];
      await gate.fetch(trusted('$_files/a.png'));
      expect(canary.lookups, ['files.example.test']);
      expect(canary.dialled, [InternetAddress('93.184.216.34')]);
    });

    for (final addresses in [
      ['127.0.0.1'],
      ['192.168.1.1'],
      ['93.184.216.34', '10.0.0.1'],
      ['::ffff:127.0.0.1'],
      ['fd00::1'],
    ]) {
      test('$addresses is refused before a connection', () async {
        canary.resolve = (_) => [
          for (final address in addresses) InternetAddress(address),
        ];
        expect(
          await failureOf(trusted('$_files/a.png')),
          GateFailure.refusedAddress,
        );
        expect(canary.dialled, isEmpty);
      });
    }

    test('the server the reader typed may be private', () async {
      canary.resolve = (_) => [InternetAddress('192.168.1.5')];
      const home = 'home.example.test';
      final context = at(MediaLevel.safe, typed: home);
      await gate.fetch(trusted('https://$home/a.png', context: context));
      expect(canary.requests, hasLength(1));

      final elsewhere = at(MediaLevel.external, server: 'other');
      expect(
        await failureOf(trusted('https://$home/a.png', context: elsewhere)),
        GateFailure.refusedAddress,
      );
      expect(canary.requests, hasLength(1));
    });

    test('the certificate has to name the host of the link', () async {
      final external = at(MediaLevel.external);
      expect(
        await failureOf(
          trusted('https://a.b.example.test/', context: external),
        ),
        GateFailure.badCertificate,
      );
      expect(canary.requests, isEmpty);
    });

    test('the next address is tried when the first one is dead', () async {
      final network = GateNetwork(
        certificates: canary.network.certificates,
        lookup: (_) async => [
          InternetAddress('93.184.216.34'),
          InternetAddress('93.184.216.35'),
        ],
        dial: (address, port) => address.address.endsWith('34')
            ? throw const SocketException('dead')
            : canary.network.dial(address, port),
      );
      final retrying = Gate(cacheDirectory: folder, network: network);
      addTearDown(retrying.close);
      await retrying.fetch(trusted('$_files/a.png'));
      expect(canary.requests, hasLength(1));
    });
  });

  test('a picture that turns out to be a film ends at once', () async {
    canary.answer = (request) {
      request.response
        ..headers.set('content-type', 'video/mp4')
        ..headers.set('content-length', '${30 << 20}')
        ..add(bytesOf([big32(16), 'ftypisom', List.filled(1 << 20, 0)]));
      return Completer<void>().future;
    };
    final url = trusted('$_files/a.png', use: MediaUse.picture);
    expect(
      await failureOf(url).timeout(const Duration(seconds: 2)),
      GateFailure.wrongType,
    );
  });

  group('a redirect is decided like a link in a message', () {
    test('and followed on the file host', () async {
      canary.answer = (request) => request.uri.path == '/a'
          ? redirect(request, 'b')
          : request.response.add(onePixelPng);
      await gate.fetch(trusted('$_files/a'));
      expect(canary.requests.map((r) => r.path), ['/a', '/b']);
    });

    for (final (name, target) in [
      ('another host', 'https://evil.example.test/a.png'),
      ('another host without a scheme', '//evil.example.test/a.png'),
      ('another port', 'https://files.example.test:8443/a.png'),
      ('plain http', 'http://files.example.test/a.png'),
      ('a private address', 'https://192.168.1.1/a.png'),
      ('this device', 'https://localhost/a.png'),
      ('a file', 'file:///etc/passwd'),
      ('nothing', ''),
      ('nonsense', 'http://['),
    ]) {
      test('to $name and refused', () async {
        canary.answer = (request) => redirect(request, target);
        expect(
          await failureOf(trusted('$_files/a.png')),
          GateFailure.refusedRedirect,
        );
        expect(canary.requests.map((r) => r.host).toSet(), {
          'files.example.test',
        });
        expect(canary.lookups.toSet(), {'files.example.test'});
      });
    }

    test('from https to a development host on http and refused', () async {
      canary.answer = (request) =>
          redirect(request, '${canary.plainOrigin}/a.png');
      expect(
        await failureOf(trusted('$_files/a.png')),
        GateFailure.refusedRedirect,
      );
      expect(canary.requests, hasLength(1));
    });

    test('three times at most', () async {
      canary.answer = (request) => redirect(request, '${request.uri}x');
      expect(
        await failureOf(trusted('$_files/a')),
        GateFailure.refusedRedirect,
      );
      expect(canary.requests, hasLength(4));
    });

    test('after one tap it stays on the same origin', () async {
      canary.answer = (request) => switch (request.uri.path) {
        '/away' => redirect(request, 'https://evil.example.test/x'),
        '/a' => redirect(request, '/b'),
        _ => request.response.add(onePixelPng),
      };
      await gate.fetch(tapped('https://other.example.test/a'));
      await expectLater(
        gate.fetch(tapped('https://other.example.test/away')),
        throwsA(
          isA<GateException>()
              .having((e) => e.failure, 'why', GateFailure.refusedRedirect)
              .having(
                (e) => e.movedTo?.host,
                'where it leads',
                'evil.example.test',
              ),
        ),
      );
      expect(canary.lookups, isNot(contains('evil.example.test')));
    });
  });

  group('the content is refused', () {
    Future<void> refuses(
      GateFailure failure,
      FutureOr<void> Function(HttpResponse response) answer, {
      MediaUse use = MediaUse.media,
    }) async {
      canary.answer = (request) => answer(request.response);
      expect(await failureOf(trusted('$_files/a.png', use: use)), failure);
      expect(
        folder.listSync(recursive: true).whereType<File>(),
        isEmpty,
        reason: 'nothing stays on disk',
      );
    }

    test(
      'when an svg calls itself a png',
      () => refuses(
        GateFailure.wrongType,
        (r) => r
          ..headers.set('content-type', 'image/png')
          ..write('<svg xmlns="x"><image href="https://evil.example"/></svg>'),
      ),
    );

    test(
      'when a playlist calls itself a video',
      () => refuses(
        GateFailure.wrongType,
        (r) => r
          ..headers.set('content-type', 'video/mp4')
          ..write('#EXTM3U\nhttps://evil.example/a.ts'),
      ),
    );

    test(
      'when a pls playlist passes for data',
      () => refuses(
        GateFailure.wrongType,
        (r) => r.write('[playlist]\nFile1=https://evil.example/a.mp3'),
      ),
    );

    test(
      'when the header says web page',
      () => refuses(
        GateFailure.wrongType,
        (r) => r
          ..headers.set('content-type', 'text/html')
          ..add(onePixelPng),
      ),
    );

    test(
      'when a video comes for an avatar',
      () => refuses(
        GateFailure.wrongType,
        (r) => r.add(bytesOf([big32(16), 'ftypisom'])),
        use: MediaUse.avatar,
      ),
    );

    test(
      'when it is compressed, so a small answer cannot grow',
      () => refuses(
        GateFailure.wrongType,
        (r) => r
          ..headers.set('content-encoding', 'gzip')
          ..add(gzip.encode(List.filled(1 << 20, 0))),
      ),
    );

    test('when it is empty', () => refuses(GateFailure.wrongType, (_) {}));

    test(
      'when the host has no file',
      () => refuses(
        GateFailure.noFile,
        (r) => r
          ..statusCode = 404
          ..add(onePixelPng),
      ),
    );

    test(
      'when an avif header claims a side that no picture has',
      () => refuses(GateFailure.tooLarge, (r) => r.add(avif(17000, 10))),
    );

    test(
      'when the header admits it is too large',
      () => refuses(GateFailure.tooLarge, (r) async {
        r
          ..bufferOutput = false
          ..contentLength = 3 << 20
          ..add(png(1, 1))
          ..add(List.filled(600, 0));
        // The gate hangs up long before this.
        await r.done;
      }, use: MediaUse.avatar),
    );

    test('and a file that is too large tells its size', () async {
      canary.answer = (request) async {
        request.response
          ..bufferOutput = false
          ..contentLength = 60 << 20
          ..add(bytesOf([big32(24), 'ftypisom', List.filled(600, 0)]));
        await request.response.done;
      };
      await expectLater(
        gate.fetch(trusted('$_files/a.mp4')),
        throwsA(
          isA<GateException>().having((it) => it.bytes, 'bytes', 60 << 20),
        ),
      );
    });

    test(
      'when it is larger than allowed and says nothing',
      () => refuses(
        GateFailure.tooLarge,
        (r) => r
          ..add(png(1, 1))
          ..add(List.filled(3 << 20, 0)),
        use: MediaUse.avatar,
      ),
    );
  });

  group('a refused answer with a long body does not block the host:', () {
    for (final (name, refuse) in <(String, void Function(HttpResponse))>[
      ('no file', (response) => response.statusCode = 404),
      (
        'a redirect to a stranger',
        (response) => response
          ..statusCode = 302
          ..headers.set('location', 'https://evil.example.test/'),
      ),
      (
        'compressed twice',
        (response) => response.headers
          ..noFolding('content-encoding')
          ..add('content-encoding', 'br')
          ..add('content-encoding', 'gzip'),
      ),
      (
        'compressed',
        (response) => response.headers.set('content-encoding', 'br'),
      ),
    ]) {
      test(name, () async {
        gate = newGate(times: _quick);
        canary.answer = (request) {
          if (request.uri.path == '/good') {
            request.response.add(onePixelPng);
          } else {
            refuse(request.response);
            request.response.add(List.filled(4 << 20, 0));
          }
        };
        for (var i = 0; i < 3; i++) {
          expect(await failureOf(trusted('$_files/$i')), isNotNull);
        }
        expect(await failureOf(trusted('$_files/good')), isNull);
      });
    }
  });

  group('time runs out', () {
    setUp(() => gate = newGate(times: _quick));

    test('when the host never answers', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      canary.answer = (_) => never.future;
      expect(await failureOf(trusted('$_files/a')), GateFailure.timedOut);
    });

    test('when the content stops halfway', () async {
      final never = Completer<void>();
      addTearDown(never.complete);
      canary.answer = (request) async {
        request.response
          ..bufferOutput = false
          ..add(onePixelPng);
        await never.future;
      };
      expect(await failureOf(trusted('$_files/a')), GateFailure.timedOut);
    });

    test('when the content trickles in without an end', () async {
      var isOver = false;
      addTearDown(() => isOver = true);
      canary.answer = (request) async {
        request.response
          ..bufferOutput = false
          ..add(onePixelPng);
        await request.response.addStream(
          Stream.periodic(
            const Duration(milliseconds: 50),
            (_) => [0],
          ).takeWhile((_) => !isOver),
        );
      };
      final watch = Stopwatch()..start();
      expect(await failureOf(trusted('$_files/a')), GateFailure.timedOut);
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    });

    test('when the host takes no connection', () async {
      final slow = Gate(
        cacheDirectory: folder,
        times: _quick,
        network: GateNetwork(
          lookup: (_) async => [InternetAddress('93.184.216.34')],
          dial: (_, _) => Completer<Socket>().future,
        ),
      );
      addTearDown(slow.close);
      await expectLater(
        slow.fetch(trusted('$_files/a')),
        throwsA(
          isA<GateException>().having(
            (e) => e.failure.isPassing,
            'may work later',
            isTrue,
          ),
        ),
      );
    });
  });

  group('one address', () {
    test('asked for many times at once is one request', () async {
      final all = [
        for (var i = 0; i < 20; i++) gate.fetch(trusted('$_files/a.png')),
      ];
      await Future.wait(all);
      expect(canary.requests, hasLength(1));
    });

    test('asked for by two uses is one request', () async {
      await Future.wait([
        gate.fetch(trusted('$_files/a.png')),
        gate.fetch(trusted('$_files/a.png', use: MediaUse.avatar)),
      ]);
      expect(canary.requests, hasLength(1));
    });

    test(
      'asked for at a lower level follows no redirect of the higher',
      () async {
        final hold = Completer<void>();
        canary.answer = (request) async {
          await hold.future;
          if (request.uri.path == '/a') {
            redirect(request, 'https://evil.example.test/b');
          } else {
            request.response.statusCode = 404;
          }
        };
        final external = gate.fetch(
          trusted('$_files/a', context: at(MediaLevel.external)),
        )..ignore();
        final safe = failureOf(trusted('$_files/a'));
        hold.complete();
        await expectLater(external, throwsA(isA<GateException>()));
        expect(await safe, GateFailure.refusedRedirect);
      },
    );

    test('is read from disk after a restart', () async {
      await gate.fetch(trusted('$_files/a.png'));
      final restarted = newGate();
      addTearDown(restarted.close);
      await restarted.fetch(trusted('$_files/a.png'));
      expect(canary.requests, hasLength(1));
    });

    test('is fetched again for another server', () async {
      final other = at(MediaLevel.safe, server: 'other');
      await gate.fetch(trusted('$_files/a.png'));
      await gate.fetch(trusted('$_files/a.png', context: other));
      expect(canary.requests, hasLength(2));
    });

    test('that failed is left alone for a while', () async {
      canary.answer = (request) => request.response.statusCode = 404;
      final url = trusted('$_files/a.png');
      expect(await failureOf(url), GateFailure.noFile);
      expect(await failureOf(url), GateFailure.noFile);
      expect(canary.requests, hasLength(1));
    });

    group('that the reader tapped is asked for once', () {
      const address = 'https://stranger.example.test/a.png';

      test('whatever comes back', () async {
        for (final status in [404, 503]) {
          canary
            ..forget()
            ..answer = (request) => request.response.statusCode = status;
          final url = tapped(address);
          final failure = await failureOf(url);
          expect(failure, isNotNull);
          for (var round = 0; round < 5; round++) {
            expect(await failureOf(url), failure);
          }
          expect(canary.requests, hasLength(1));
          gate.askAgain(url);
          expect(await failureOf(url), failure);
          expect(canary.requests, hasLength(2), reason: 'a new tap');
          gate.askAgain(url);
        }
      });

      test('also after the file is gone', () async {
        final file = await gate.fetch(tapped(address));
        await gate.fetch(tapped(address));
        await file.file.delete();
        expect(await failureOf(tapped(address)), GateFailure.notHere);
        expect(canary.requests, hasLength(1));
        gate.askAgain(tapped(address));
        await gate.fetch(tapped(address));
        expect(canary.requests, hasLength(2));
      });

      test('and goes on when it leaves the screen', () async {
        final hold = Completer<void>();
        canary.answer = (request) async {
          await hold.future;
          request.response.add(onePixelPng);
        };
        final first = gate.fetch(tapped(address));
        gate.leave(tapped(address));
        hold.complete();
        await first;
        await gate.fetch(tapped(address));
        expect(canary.requests, hasLength(1));
      });
    });

    for (final status in [408, 429, 500]) {
      test('that answers $status is tried again soon', () async {
        gate = newGate(times: _quick);
        canary.answer = (request) => request.response.statusCode = status;
        final url = trusted('$_files/a.png');
        expect(await failureOf(url), GateFailure.unreachable);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(await failureOf(url), GateFailure.unreachable);
        expect(canary.requests, hasLength(2));
      });
    }

    test('that was unreachable is tried again soon', () async {
      var isDown = true;
      final network = GateNetwork(
        certificates: canary.network.certificates,
        lookup: canary.network.lookup,
        dial: (address, port) => isDown
            ? throw const SocketException('down')
            : canary.network.dial(address, port),
      );
      gate = Gate(cacheDirectory: folder, network: network, times: _quick);
      final url = trusted('$_files/a.png');
      expect(await failureOf(url), GateFailure.unreachable);
      isDown = false;
      expect(await failureOf(url), GateFailure.unreachable);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(await failureOf(url), isNull);
    });
  });

  test('closing stops what runs and what waits for a turn', () async {
    final hold = Completer<void>();
    canary.answer = (_) => hold.future;
    final all = [for (var i = 0; i < 3; i++) failureOf(trusted('$_files/$i'))];
    while (canary.requests.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    gate.close();
    expect(await Future.wait(all), everyElement(GateFailure.cancelled));
    hold.complete();
    expect(canary.requests, hasLength(2));
  });

  test('one that is stopped at once looks for no host', () async {
    final hosts = <String>[];
    canary.resolve = (host) {
      hosts.add(host);
      return [InternetAddress('93.184.216.34')];
    };
    final url = trusted('$_files/a.png');
    final cancelled = failureOf(url);
    gate.cancel(url);
    expect(await cancelled, GateFailure.cancelled);
    final closed = failureOf(trusted('$_files/b.png'));
    gate.close();
    expect(await closed, GateFailure.cancelled);
    expect(hosts, isEmpty);
  });

  test('two requests run at a time for one host, and six in all', () async {
    final hold = Completer<void>();
    canary.answer = (request) async {
      await hold.future;
      request.response.add(onePixelPng);
    };
    final external = at(MediaLevel.external);
    final all = [
      for (final host in ['a', 'b', 'c', 'd'])
        for (var i = 0; i < 3; i++)
          gate.fetch(
            trusted('https://$host.example.test/$i', context: external),
          ),
    ];
    while (canary.requests.length < 6) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(canary.requests, hasLength(6));
    expect(canary.requests.where((r) => r.host.startsWith('a')), hasLength(2));
    hold.complete();
    await Future.wait(all);
    expect(canary.requests, hasLength(12));
  });

  group('a load that is left', () {
    late Completer<void> hold;
    setUp(() {
      hold = Completer();
      canary.answer = (request) async {
        await hold.future;
        request.response.add(onePixelPng);
      };
    });

    Future<void> untilAsked(int times) async {
      while (canary.requests.length < times) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('gives its turn to the next one', () async {
      final [first, second, third] = [
        for (var i = 0; i < 3; i++) trusted('$_files/$i'),
      ];
      final left = failureOf(first);
      final shown = failureOf(second);
      final next = failureOf(third);
      await untilAsked(2);
      gate.leave(first);
      expect(await left, GateFailure.cancelled);
      await untilAsked(3);
      hold.complete();
      expect(await Future.wait([shown, next]), [null, null]);
      expect(await failureOf(first), isNull);
    });

    test('goes on while somebody else waits for it', () async {
      final url = trusted('$_files/a');
      final all = [failureOf(url), failureOf(url)];
      await untilAsked(1);
      gate.leave(url);
      hold.complete();
      expect(await Future.wait(all), [null, null]);
      expect(canary.requests, hasLength(1));
    });
  });

  test('a load tells how far it is', () async {
    canary.answer = (request) async {
      final response = request.response
        ..bufferOutput = false
        ..contentLength = 1000
        ..add(bytesOf([onePixelPng, List.filled(600 - onePixelPng.length, 0)]));
      await response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      response.add(List.filled(400, 0));
    };
    final told = <(int, int?)>[];
    await gate.fetch(
      trusted('$_files/a'),
      onProgress: (received, total) => told.add((received, total)),
    );
    expect(told.last, (1000, 1000));
  });

  test('a picture too large to decode is kept with the size it says', () async {
    canary.answer = (request) => request.response.add(avif(6000, 4000));
    final fetched = await gate.fetch(trusted('$_files/a.avif'));
    expect(fetched.size, const Size(6000, 4000));
  });

  group('a picture is measured when it is here', () {
    for (final (name, bytes, size) in [
      ('as it is', gif(300, 200), const Size(300, 200)),
      ('the way up it was taken', turnedJpeg, const Size(4, 8)),
      ('unless this device cannot open it', png(3, 2), null),
    ]) {
      test(name, () async {
        canary.answer = (request) => request.response.add(bytes);
        final url = trusted('$_files/a');
        expect(gate.sizeOf(url), isNull);
        await gate.fetch(url);
        expect(gate.sizeOf(url), size);
        gate.close();
        gate = newGate();
        await gate.fetch(url);
        expect(gate.sizeOf(url), size);
        expect(canary.requests, hasLength(1));
      });
    }
  });

  test('an emoji pack is asked for again, and the old one helps out', () async {
    final url = trusted('$_files/pack.json', use: MediaUse.emojiPack);
    Future<String> read() async =>
        utf8.decode(await (await gate.fetch(url)).readBytes());
    var pack = '{"emoji":1}';
    canary.answer = (request) => request.response.write(pack);
    expect(await read(), pack);
    pack = '{"emoji":2}';
    expect(await read(), pack);
    canary.answer = (request) => request.response.statusCode = 500;
    expect(await read(), pack);
  });

  group('sound that a browser recorded as WebM', () {
    test('is kept as a file that every player reads', () async {
      final format = Platform.isMacOS ? MediaFormat.caf : MediaFormat.ogg;
      canary.answer = (request) => request.response.add(webmSound());
      final fetched = await gate.fetch(trusted('$_files/voice.webm'));
      expect(fetched.format, format);
      final again = await newGate().fetch(trusted('$_files/voice.webm'));
      expect(again.format, format);
      expect(canary.requests, hasLength(1));
    });

    test('is refused from a host as the file that only we write', () async {
      canary.answer = (request) =>
          request.response.add(opusIn(webmSound())!.toCaf());
      expect(await failureOf(trusted('$_files/a.caf')), GateFailure.wrongType);
    });

    test('stays as it is when we cannot read it', () async {
      final video = webmSound(tracks: [webmTrack(codec: 'V_VP8')]);
      canary.answer = (request) => request.response.add(video);
      final fetched = await gate.fetch(trusted('$_files/a.webm'));
      expect(fetched.format, MediaFormat.webm);
      expect(await fetched.readBytes(), video);
    });
  });

  test(
    'a load that the reader stopped ends, also when they tapped it',
    () async {
      final arrived = Completer<void>();
      canary.answer = (request) async {
        arrived.complete();
        await request.response.done;
      };
      final url = tapped('https://photos.example.test/a.mp4');
      final failure = failureOf(url);
      await arrived.future;
      gate.cancel(url);
      expect(await failure, GateFailure.cancelled);
    },
  );

  group('the cache', () {
    test('drops the file used longest ago when it is full', () async {
      gate = newGate(mostCachedBytes: onePixelPng.length * 2);
      Future<void> show(String name) => gate.fetch(trusted('$_files/$name'));
      await show('a');
      await show('b');
      await show('a');
      await show('c');
      canary.forget();
      await show('a');
      expect(canary.requests, isEmpty);
      await show('b');
      expect(canary.requests, hasLength(1));
    });

    test('forgets a server and keeps the others', () async {
      final other = at(MediaLevel.safe, server: 'other');
      await gate.fetch(trusted('$_files/a'));
      await gate.fetch(trusted('$_files/a', context: other));
      await gate.forgetServer('net');
      expect(folder.listSync(recursive: true).whereType<File>(), hasLength(1));
      canary.forget();
      await gate.fetch(trusted('$_files/a', context: other));
      expect(canary.requests, isEmpty);
    });

    group('of a chat that may leave nothing behind', () {
      GateContext secret(String chat, {String server = 'net'}) =>
          at(MediaLevel.safe, server: server).untilClosed(chat);
      List<File> files() =>
          folder.listSync(recursive: true).whereType<File>().toList();

      test('is gone when the chat closes', () async {
        await gate.fetch(trusted('$_files/a'));
        await gate.fetch(trusted('$_files/a', context: secret('#tea')));
        await gate.fetch(trusted('$_files/a', context: secret('#milk')));
        expect(files(), hasLength(3));
        await gate.forgetChat('net', '#tea');
        expect(files(), hasLength(2));
        canary.forget();
        await gate.fetch(trusted('$_files/a', context: secret('#milk')));
        expect(canary.requests, isEmpty);
        await gate.fetch(trusted('$_files/a', context: secret('#tea')));
        expect(canary.requests, hasLength(1));
      });

      test('spares what the chat loads while the rest goes', () async {
        const key = (server: 'net', chat: '#tea', address: 'x');
        final cache = MediaCache(folder, mostBytes: 100);
        Future<File> load() async =>
            (await cache.keep(await cache.newPart(), key, .png)).file;
        final old = await load();
        for (var index = 0; index < 500; index++) {
          File('${old.parent.path}/$index.png').createSync();
        }
        final leaving = cache.forget('net', chat: '#tea');
        final next = await load();
        await leaving;
        expect(files().map((file) => file.path), [next.path]);
      });

      test('is gone at the next start', () async {
        await gate.fetch(trusted('$_files/a'));
        await gate.fetch(trusted('$_files/b', context: secret('#tea')));
        final restarted = newGate();
        addTearDown(restarted.close);
        await restarted.fetch(trusted('$_files/a'));
        expect(files(), hasLength(1));
      });

      test('is gone with the server', () async {
        await gate.fetch(trusted('$_files/a', context: secret('#tea')));
        await gate.forgetServer('net');
        expect(files(), isEmpty);
      });
    });

    test('survives the system clearing its folder', () async {
      final kept = await gate.fetch(trusted('$_files/a'));
      await kept.file.delete();
      await gate.fetch(trusted('$_files/a'));
      expect(canary.requests, hasLength(2));
    });

    test('drops downloads that never finished', () async {
      await File('${folder.path}/7.part').writeAsString('half');
      final cache = MediaCache(folder, mostBytes: 100);
      expect(
        await cache.find((server: 'net', chat: null, address: 'x')),
        isNull,
      );
      expect(folder.listSync(), isEmpty);
    });
  });

  group('an encrypted file', () {
    final sender = ObbyClient(const Config(nick: 'iris'))
      ..seedRandom(Uint8List(32));
    tearDownAll(sender.close);

    /// The host has [content], and only who has the answer can open it.
    EncryptedFile serve(List<int> content) {
      final (:key, :nonce, :upload) = sender.encryptFile(
        Uint8List.fromList(content),
      );
      canary.answer = (request) {
        request.response.headers.contentType = ContentType.binary;
        request.response.add(upload);
      };
      return EncryptedFile(
        url: '$_files/a.obb',
        key: key,
        nonce: nonce,
        mime: 'image/png',
        name: 'a.png',
        size: content.length,
      );
    }

    TrustedUrl of(EncryptedFile file, {MediaUse use = MediaUse.picture}) =>
        trusted(file.url, use: use, file: file);

    test('is opened before anything looks at it', () async {
      final fetched = await gate.fetch(of(serve(onePixelPng)));
      expect(await fetched.readBytes(), onePixelPng);
      expect(fetched.format, MediaFormat.png);
      expect(fetched.size, const Size(1, 1));
      final files = folder.listSync(recursive: true).whereType<File>();
      expect(files.map((it) => it.path), [fetched.file.path]);
    });

    test('that does not open leaves nothing behind', () async {
      final other = serve(onePixelPng);
      serve(onePixelPng);
      expect(await failureOf(of(other)), GateFailure.altered);
      expect(folder.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('is never taken for the one that another key opens', () async {
      final other = serve(onePixelPng);
      final file = serve(onePixelPng);
      await gate.fetch(of(file));
      expect(await failureOf(of(other)), GateFailure.altered);
      expect(await failureOf(trusted(file.url)), GateFailure.wrongType);
    });

    for (final (what, content) in [
      ('a drawing that can name addresses', '<svg xmlns="http://a.test"/>'),
      ('a page', '<!DOCTYPE html><script>1</script>'),
      ('a document', '%PDF-1.7'),
      ('data', '{"a": 1}'),
    ]) {
      test('that says it is a picture and is $what is none', () async {
        final file = serve(latin1.encode(content));
        expect(await failureOf(of(file)), GateFailure.wrongType);
        final fetched = await gate.fetch(of(file).asFile);
        expect(canary.requests, hasLength(1));
        expect(await fetched.readBytes(), latin1.encode(content));
        expect(fetched.format.kind, MediaKind.document);
      });
    }

    test('is kept as it is when nothing shows it', () async {
      final fetched = await gate.fetch(
        of(serve(webmSound()), use: MediaUse.file),
      );
      expect(await fetched.readBytes(), webmSound());
      expect(fetched.format, MediaFormat.webm);
    });

    test('is measured when it becomes a picture after it was saved', () async {
      final file = serve(onePixelPng);
      await gate.fetch(of(file).asFile);
      expect(gate.sizeOf(of(file)), isNull);
      final shown = await gate.fetch(of(file));
      expect(shown.size, const Size(1, 1));
      expect(gate.sizeOf(of(file)), const Size(1, 1));
      final large = serve(avif(16000, 16000));
      await gate.fetch(of(large).asFile);
      final tooLarge = await gate.fetch(of(large));
      expect(tooLarge.size, const Size(16000, 16000));
      expect(canary.requests, hasLength(2));
    });

    test('that the reader stops while it opens goes nowhere', () async {
      final file = of(serve(Uint8List(mostEncryptedBytes))).asFile;
      final failure = failureOf(file);
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        final part = File('${folder.path}/0.part');
        return !part.existsSync() ||
            part.lengthSync() < mostEncryptedBytes + encryptionLength;
      });
      gate.cancel(file);
      expect(await failure, GateFailure.cancelled);
    });

    for (final tellsLength in [true, false]) {
      test('that is too large is refused, '
          '${tellsLength ? 'before' : 'while'} it loads', () async {
        final file = serve(onePixelPng);
        canary.answer = (request) {
          final bytes = Uint8List(mostEncryptedBytes + encryptionLength + 1);
          if (tellsLength) request.response.contentLength = bytes.length;
          request.response.add(bytes);
        };
        expect(await failureOf(of(file)), GateFailure.tooLarge);
      });
    }

    test('stays encrypted on its way through a redirect', () async {
      final file = serve(onePixelPng);
      final answer = canary.answer;
      canary.answer = (request) => request.uri.path == '/a.obb'
          ? redirect(request, '/b')
          : answer(request);
      final fetched = await gate.fetch(of(file));
      expect(await fetched.readBytes(), onePixelPng);
    });
  });

  group('a picture inside an emoji pack', () {
    Future<GateFailure?> unpack(String data) {
      final context = at(MediaLevel.off);
      final pack = tapped('$_files/pack.json');
      final decision = decideEmojiImage(data, pack, context) as LoadIt;
      return failureOf(decision.url);
    }

    test('is shown without a request', () async {
      expect(
        await unpack(
          '${Uri.dataFromBytes(onePixelPng, mimeType: 'image/png')}',
        ),
        isNull,
      );
      expect(canary.heardNothing, isTrue);
    });

    test('is a raster image or nothing', () async {
      expect(await unpack('data:image/svg+xml,<svg/>'), GateFailure.wrongType);
      expect(await unpack('data:image/png;base64,%%%'), GateFailure.wrongType);
      expect(await unpack('data:image/png,'), GateFailure.wrongType);
      final large = Uri.dataFromBytes([
        ...png(1, 1),
        ...List.filled(1 << 20, 0),
      ]);
      expect(
        await unpack('data:image/png${'$large'.substring(29)}'),
        GateFailure.wrongType,
      );
    });
  });

  group('outside the gate', () {
    setUp(() {
      final before = HttpOverrides.current;
      installNetworkGuard();
      addTearDown(() => HttpOverrides.global = before);
    });

    test('an http client throws', () {
      expect(HttpClient.new, throwsA(isA<UngatedRequestError>()));
      expect(
        () => HttpClient(context: SecurityContext()),
        throwsA(isA<UngatedRequestError>()),
      );
    });

    test('a web socket throws', () async {
      // The test runner already opened a web socket in this isolate.
      expect(await Isolate.run(_opensWebSocketBehindGuard), isFalse);
    });

    test('the gate still works', () async {
      gate = newGate();
      await gate.fetch(trusted('$_files/a.png'));
      expect(canary.requests, hasLength(1));
    });

    test('a new isolate has to install the guard itself', () async {
      expect(await Isolate.run(_opensClient), isTrue);
      expect(await Isolate.run(_opensClientBehindGuard), isFalse);
    });
  });
}

bool _opensClient() {
  try {
    HttpClient().close();
    return true;
    // The guard throws an error on purpose, so nobody handles it in the app.
    // ignore: avoid_catching_errors
  } on UngatedRequestError {
    return false;
  }
}

Future<bool> _opensWebSocketBehindGuard() async {
  installNetworkGuard();
  try {
    await WebSocket.connect('ws://127.0.0.1:1');
    return true;
    // The guard throws an error on purpose, so nobody handles it in the app.
    // ignore: avoid_catching_errors
  } on UngatedRequestError {
    return false;
  }
}

bool _opensClientBehindGuard() {
  installNetworkGuard();
  return _opensClient();
}
