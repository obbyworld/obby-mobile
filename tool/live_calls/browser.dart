import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Draws frames as a phone does, and lets a test play the plugin.
final class LiveBinding extends LiveTestWidgetsFlutterBinding {
  new() {
    framePolicy = .fullyLive;
    runApp(const SizedBox());
  }

  @override
  bool get overrideHttpClient => false;
}

/// A browser without a window that does the work of the WebRTC plugin, since a
/// test has no native code. Its microphone beeps and its camera shows a clock.
final class Browser {
  new _(this._process, this._folder, this._page, this._socket) {
    _socket.listen(_onMessage);
  }

  static const _program =
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  static const _methods = MethodChannel('FlutterWebRTC.Method');
  static const _events = EventChannel('FlutterWebRTC.Event');

  static Future<Browser> start() async {
    // A browser gives the camera only to a page from this machine.
    final page = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    page.listen((request) => request.response.close());
    final folder = Directory.systemTemp.createTempSync('browser');
    final process = await Process.start(_program, [
      '--headless=new',
      '--user-data-dir=${folder.path}',
      '--remote-debugging-port=0',
      '--use-fake-device-for-media-stream',
      '--use-fake-ui-for-media-stream',
      '--no-first-run',
      'http://localhost:${page.port}',
    ]);
    unawaited(process.stdout.drain<void>());
    final opened = Completer<Uri>();
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final at = line.indexOf('ws://');
          if (at >= 0 && !opened.isCompleted) {
            opened.complete(Uri.parse(line.substring(at)));
          }
        });
    final address = await opened.future.timeout(const Duration(seconds: 60));
    final browser = Browser._(
      process,
      folder,
      page,
      await WebSocket.connect('${await _findPage(address, page.port)}'),
    );
    addTearDown(browser._stop);
    await browser._ask('Runtime.enable');
    await browser._ask('Runtime.addBinding', {'name': 'emit'});
    final script = File('tool/live_calls/webrtc.js').readAsStringSync();
    await browser.run('{$script}');
    browser._takeOver();
    return browser;
  }

  static Future<Object?> _findPage(Uri browser, int port) async {
    final http = HttpClient();
    while (true) {
      final request = await http.getUrl(
        Uri(
          scheme: 'http',
          host: browser.host,
          port: browser.port,
          path: 'json',
        ),
      );
      final answer = await utf8.decodeStream(await request.close());
      for (final target in jsonDecode(answer) as List<Object?>) {
        if (target
            case {
              'url': final String url,
              'webSocketDebuggerUrl': final String found,
            }
            when url.contains(':$port')) {
          return found;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  final Process _process;
  final Directory _folder;
  final HttpServer _page;
  final WebSocket _socket;
  final Map<int, Completer<Object?>> _asked = {};
  final Map<String, MockStreamHandlerEventSink> _sinks = {};
  int _lastId = 0;

  Future<Object?> run(String script) async {
    final answer = await _ask('Runtime.evaluate', {
      'expression': script,
      'awaitPromise': true,
      'returnByValue': true,
    });
    return switch (answer) {
      {'exceptionDetails': final details} => throw PlatformException(
        code: 'browser',
        message: '$details',
      ),
      {'result': {'value': final value}} => value,
      _ => null,
    };
  }

  Future<Object?> _ask(String method, [Map<String, Object?>? parameters]) {
    final id = ++_lastId;
    final asked = _asked[id] = Completer();
    _socket.add(
      jsonEncode({'id': id, 'method': method, 'params': parameters ?? {}}),
    );
    return asked.future;
  }

  void _onMessage(Object? message) {
    switch (jsonDecode(message! as String)) {
      case {'id': final int id, 'result': final Object? result}:
        _asked.remove(id)?.complete(result);
      case {'id': final int id, 'error': final Object? error}:
        _asked.remove(id)?.completeError(StateError('$error'));
      case {
        'method': 'Runtime.bindingCalled',
        'params': {'payload': final String payload},
      }:
        final event = jsonDecode(payload) as Map<String, Object?>;
        _sinks[event['peerConnectionId']]?.success(event);
    }
  }

  void _takeOver() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(_methods, _onCall)
          ..setMockStreamHandler(_events, _listenTo(''));
    addTearDown(() => messenger.setMockMethodCallHandler(_methods, null));
  }

  MockStreamHandler _listenTo(String id) => MockStreamHandler.inline(
    onListen: (_, sink) => _sinks[id] = sink,
    onCancel: (_) => _sinks.remove(id),
  );

  Future<Object?> _onCall(MethodCall call) async {
    final answer = await run(
      'answer(${jsonEncode(call.method)}, ${jsonEncode(call.arguments)})',
    );
    if (answer case {'peerConnectionId': final String id}
        when call.method == 'createPeerConnection') {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            EventChannel('FlutterWebRTC/peerConnectionEvent$id'),
            _listenTo(id),
          );
    }
    return answer;
  }

  Future<void> _stop() async {
    await _socket.close();
    _process.kill();
    await _process.exitCode;
    await _page.close(force: true);
    _folder.deleteSync(recursive: true);
  }
}
