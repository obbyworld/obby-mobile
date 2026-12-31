import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/secret.dart';

import '../../../tool/leak_chat/canary.dart';
import 'sample_files.dart';

const _files = 'https://files.example.test';
const _open = 'https://open.example.test/put';

void main() {
  late Canary canary;
  late Directory folder;
  late Gate gate;
  late File file;
  var tokens = 0;

  final context = GateContext(
    server: 'net',
    level: MediaLevel.off,
    trustedOrigins: const [_files, _open],
  );
  final tokenHost = TokenHost(_files, () async => Secret('token${++tokens}'));
  final openHost = OpenHost(_open);

  setUpAll(() async => canary = await Canary.start());
  tearDownAll(() => canary.stop());
  setUp(() async {
    tokens = 0;
    folder = await Directory.systemTemp.createTemp('upload');
    file = File('${folder.path}/secret-folder-name.png')
      ..writeAsBytesSync(onePixelPng);
    canary
      ..forget()
      ..resolve = (_) => [InternetAddress('93.184.216.34')];
    gate = Gate(
      cacheDirectory: folder,
      network: canary.network,
      times: const GateTimes(
        firstByte: Duration(milliseconds: 300),
        uploadSilence: Duration(milliseconds: 300),
        uploadAnswer: Duration(milliseconds: 300),
      ),
    );
  });
  tearDown(() async {
    gate.close();
    await folder.delete(recursive: true);
  });

  Upload uploadTo(
    FileHost host, {
    String name = 'cat.png',
    OnProgress? onProgress,
  }) => Upload(
    gate,
    host,
    context,
    file: file,
    name: name,
    mimeType: 'image/png',
    onProgress: onProgress,
  );

  Future<UploadFailure?> failureOf(Upload upload) async {
    try {
      await upload.run();
      return null;
    } on UploadException catch (error) {
      return error.failure;
    }
  }

  Future<Uint8List> bodyOf(HttpRequest request) async {
    final body = BytesBuilder();
    await request.forEach(body.add);
    return body.takeBytes();
  }

  /// Takes the whole file, and answers with [status], [json] and [location].
  Future<Uint8List> take(
    HttpRequest request, {
    int status = 200,
    Object? json,
    String? location,
  }) async {
    final body = await bodyOf(request);
    request.response.statusCode = status;
    if (location != null) request.response.headers.set('location', location);
    if (json != null) request.response.write(jsonEncode(json));
    return body;
  }

  test('a host with tokens gets the file, a token and nothing else', () async {
    late String body;
    canary.answer = (request) async => body = latin1.decode(
      await take(request, json: {'saved_url': '/uploads/1.png'}),
    );
    final progress = <(int, int?)>[];
    final uploaded = await uploadTo(
      tokenHost,
      onProgress: (sent, total) => progress.add((sent, total)),
    ).run();
    expect(uploaded, (address: '$_files/uploads/1.png', isOnHost: true));
    final (:host, :path, :headers) = canary.requests.single;
    expect((host, path), ('files.example.test', '/upload'));
    expect(headers.value('authorization'), 'Bearer token1');
    final sent = <String>[];
    headers.forEach((name, _) => sent.add(name));
    expect(
      sent,
      unorderedEquals([
        'host', 'user-agent', 'accept', 'accept-encoding', 'authorization',
        'content-type', 'content-length', //
      ]),
    );
    expect(body, contains('name="file"; filename="cat.png"\r\n'));
    expect(body, contains(latin1.decode(onePixelPng)));
    expect(body, isNot(contains('secret-folder-name')));
    expect(progress.last, (onePixelPng.length, onePixelPng.length));
  });

  test('an open host gets the file and no login', () async {
    late Uint8List body;
    canary.answer = (request) async =>
        body = await take(request, status: 201, location: '/get/1.png');
    final uploaded = await uploadTo(openHost, name: 'my "cät".png').run();
    expect(uploaded.address, 'https://open.example.test/get/1.png');
    expect(body, onePixelPng);
    final headers = canary.requests.single.headers;
    expect(headers.value('authorization'), isNull);
    expect(headers.value('content-type'), 'image/png');
    expect(
      headers.value('content-disposition'),
      "inline; filename*=UTF-8''my%20%22c%C3%A4t%22.png",
    );
    expect(tokens, 0);
  });

  test('a name cannot add a header or a part to the form', () async {
    late String body;
    canary.answer = (request) async =>
        body = latin1.decode(await take(request, json: {'saved_url': '/1'}));
    await uploadTo(tokenHost, name: 'a"\r\nx: y\r\n\r\n.png').run();
    expect(body, contains('filename="a___x: y____.png"\r\n'));
  });

  test('a redirect never gets the file or the token', () async {
    for (final status in [301, 302, 303, 307, 308]) {
      canary
        ..forget()
        ..answer = (request) =>
            take(request, status: status, location: 'https://b.example.test/');
      expect(await failureOf(uploadTo(tokenHost)), UploadFailure.refused);
      expect(canary.requests, hasLength(1));
      expect(canary.lookups, ['files.example.test']);
    }
  });

  test('an address on another host is told apart', () async {
    canary.answer = (request) => take(
      request,
      status: 201,
      location: 'https://other.example.test/1.png',
    );
    expect(await uploadTo(openHost).run(), (
      address: 'https://other.example.test/1.png',
      isOnHost: false,
    ));
  });

  for (final saved in [
    null,
    'javascript:alert(1)',
    'http://files.example.test/1.png',
    'https://user:word@files.example.test/1.png',
    'https://127.0.0.1/1.png',
  ]) {
    test('the answer ${jsonEncode(saved)} is no address', () async {
      canary.answer = (request) => take(request, json: {'saved_url': ?saved});
      expect(await failureOf(uploadTo(tokenHost)), UploadFailure.badAnswer);
    });
  }

  test('a path cannot lead to another host or add a line', () async {
    canary.answer = (request) =>
        take(request, json: {'saved_url': '//b.example.test/1\r\nQUIT x'});
    final uploaded = await uploadTo(tokenHost).run();
    expect(uploaded.address, '$_files//b.example.test/1%0D%0AQUIT%20x');
    expect(uploaded.isOnHost, isTrue);
  });

  for (final (status, failure) in [
    (400, UploadFailure.refused),
    (401, UploadFailure.refused),
    (413, UploadFailure.tooLarge),
    (415, UploadFailure.wrongType),
    (429, UploadFailure.unreachable),
    (500, UploadFailure.refused),
    (503, UploadFailure.unreachable),
  ]) {
    test('$status means ${failure.name}', () async {
      canary.answer = (request) => take(request, status: status);
      expect(await failureOf(uploadTo(tokenHost)), failure);
    });
  }

  test('a host on the private network gets nothing', () async {
    canary.resolve = (_) => [InternetAddress('192.168.1.1')];
    expect(await failureOf(uploadTo(tokenHost)), UploadFailure.unreachable);
    final byNumber = OpenHost('https://192.168.1.1/put');
    expect(await failureOf(uploadTo(byNumber)), UploadFailure.refused);
    expect(canary.requests, isEmpty);
  });

  test('a file that is gone sends nothing and asks for no token', () async {
    file.deleteSync();
    expect(await failureOf(uploadTo(tokenHost)), UploadFailure.noFile);
    expect(tokens, 0);
    expect(canary.heardNothing, isTrue);
  });

  group('a large file', () {
    setUp(() => file.writeAsBytesSync(Uint8List(20 << 20)));

    test('tells how far it is, and stops when it is cancelled', () async {
      var received = 0;
      final hasEnded = Completer<void>();
      canary.answer = (request) async {
        try {
          await for (final part in request) {
            received += part.length;
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        } on HttpException {
          hasEnded.complete();
        }
      };
      late Upload upload;
      final progress = <int>[];
      upload = uploadTo(
        tokenHost,
        onProgress: (sent, _) {
          progress.add(sent);
          if (sent > 1 << 20) upload.cancel();
        },
      );
      expect(await failureOf(upload), UploadFailure.cancelled);
      await hasEnded.future;
      expect(received, lessThan(5 << 20));
      expect(progress, orderedEquals([...progress]..sort()));
      expect(progress.last, lessThan(5 << 20));
    });

    test('that the host refuses early says why', () async {
      canary.answer = (request) async {
        request.response.statusCode = 413;
        await request.response.close();
      };
      expect(await failureOf(uploadTo(tokenHost)), UploadFailure.tooLarge);
    });

    test('ends when the host takes no more of it', () async {
      canary.answer = (request) => Completer<void>().future;
      expect(await failureOf(uploadTo(tokenHost)), UploadFailure.unreachable);
    });
  });

  test('a cancel while the token is on its way sends nothing', () async {
    final token = Completer<Secret>();
    final upload = uploadTo(TokenHost(_files, () => token.future));
    final failure = failureOf(upload);
    await pumpEventQueue();
    upload.cancel();
    token.complete(const Secret('late'));
    expect(await failure, UploadFailure.cancelled);
    expect(canary.heardNothing, isTrue);
  });

  test('a host without an answer ends it', () async {
    canary.answer = (request) async {
      await bodyOf(request);
      await Completer<void>().future;
    };
    expect(await failureOf(uploadTo(tokenHost)), UploadFailure.unreachable);
  });

  group('what a host takes', () {
    test('comes from the host, without a token', () async {
      canary.answer = (request) => request.response.write(
        jsonEncode({
          'max_size': 1000,
          'allowed_extensions': ['.PNG', 'jpg', 3],
        }),
      );
      final limits = await limitsOf(gate, tokenHost, context);
      expect(limits.mostBytes, 1000);
      expect(limits.endings, {'png', 'jpg'});
      final (host: _, :path, :headers) = canary.requests.single;
      expect(path, '/upload/info');
      expect(headers.value('authorization'), isNull);
      expect(tokens, 0);
    });

    for (final (what, answer)
        in <(String, FutureOr<void> Function(HttpRequest request))>[
          ('nothing', (request) => request.response.statusCode = 404),
          ('no text', (request) => request.response.add([0xff, 0xfe])),
          ('a list', (request) => request.response.write('[]')),
          ('too much', (request) => request.response.write(' ' * (1 << 20))),
          ('never', (_) => Completer<void>().future),
        ]) {
      test('stays open when it says $what', () async {
        canary.answer = answer;
        final limits = await limitsOf(gate, tokenHost, context);
        expect(limits.mostBytes, isNull);
        expect(limits.endings, isEmpty);
      });
    }
  });

  group('another request to the host', () {
    test('has a token of its own and hands back what the host said', () async {
      late String heard;
      canary.answer = (request) async {
        heard = await utf8.decodeStream(request);
        request.response
          ..statusCode = 409
          ..write('That name is taken');
      };
      final answer = await askHost(
        gate,
        tokenHost,
        context,
        method: 'POST',
        path: ['emoji', 'a pack/1'],
        body: (mimeType: 'application/json', bytes: utf8.encode('{}')),
      );
      expect(answer, (status: 409, text: 'That name is taken'));
      expect(heard, '{}');
      final (host: _, :path, :headers) = canary.requests.single;
      expect(path, '/emoji/a%20pack%2F1');
      expect(headers.value('authorization'), 'Bearer token1');
      expect(headers.value('content-type'), 'application/json');
      expect(headers.value('content-length'), '2');
    });

    test('deletes, and takes an empty answer', () async {
      canary.answer = (request) {
        expect(request.method, 'DELETE');
        request.response.statusCode = 204;
      };
      expect(
        await askHost(
          gate,
          tokenHost,
          context,
          method: 'DELETE',
          path: ['emoji', '7'],
        ),
        (status: 204, text: ''),
      );
    });

    test('follows no redirect', () async {
      canary.answer = (request) => request.response
        ..statusCode = 307
        ..headers.set('location', 'https://other.example.test/');
      final answer = await askHost(gate, tokenHost, context, path: ['emoji']);
      expect(answer?.status, 307);
      expect(canary.requests, hasLength(1));
    });

    test('leaves the service of the host under no name', () async {
      for (final name in ['', '.', '..']) {
        expect(
          await askHost(gate, tokenHost, context, path: ['emoji', name]),
          isNull,
        );
      }
      expect(canary.heardNothing, isTrue);
      expect(tokens, 0);
    });

    test('never leaves without a token or for a host nobody named', () async {
      final noToken = TokenHost(_files, () async => null);
      final stranger = TokenHost(
        'https://stranger.example.test',
        () async => const Secret('token'),
      );
      for (final host in [noToken, stranger]) {
        expect(await askHost(gate, host, context, path: ['emoji']), isNull);
      }
      expect(canary.heardNothing, isTrue);
    });
  });
}
