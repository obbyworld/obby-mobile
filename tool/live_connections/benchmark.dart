// Printing is what this program is for.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';

import '../../test/engine/engine_fixture.dart';
import '../../test/engine/scripted_server.dart';

/// Measures the connections in a debug build, so a phone with a release build
/// has less to do:
///
///     flutter test tool/live_connections/benchmark.dart
void main() {
  setUpAll(drawFrames);

  test('from the tap to registered', () async {
    final phone = await Phone.start()
      ..addServer('obby', port: 16667, nick: 'connbench');
    final session = (await phone.connect())['obby']!;
    await session.untilRegistered();
    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      session.send(const CommandQuit());
      await session.state.until((it) => it.phase != .registered);
      final tap = Stopwatch()..start();
      session.connect();
      await session.state.until((it) => it.phase == .registered);
      times.add(tap.elapsedMilliseconds);
    }
    print('from the tap to registered: $times ms');
  });

  test('a burst of 5000 messages', () async {
    final server = await _startFlooder();
    final phone = await Phone.start()
      ..addServer('one', port: server.port, channels: ['#tea']);
    final session = (await phone.connect())['one']!;
    await session.untilRegistered();
    session.membersOf('#tea').addListener(() {});
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final idle = await _watch(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    var changes = 0;
    session.targets.addListener(() => changes++);
    final burst = await _watch(() async {
      server.flood.send(5000);
      await session
          .timelineOf('#tea')
          .changes
          .firstWhere((it) => it.added.lastOrNull?.message.text == '4999');
    });
    print('idle: $idle');
    print('burst: $burst, $changes changes of the list');
  });

  test('one server floods and another one is calm', () async {
    final (loud, calm) = (await _startFlooder(), await ScriptedServer.start());
    final phone = await Phone.start()
      ..addServer('loud', port: loud.port, channels: ['#tea'])
      ..addServer('calm', port: calm.port, channels: ['#tea']);
    final connections = await phone.connect();
    final session = connections['calm']!;
    for (final id in ['loud', 'calm']) {
      await connections[id]!.untilRegistered();
    }

    Future<int> delivery(int number) async {
      final wait = Stopwatch()..start();
      final arrived = session
          .timelineOf('#tea')
          .changes
          .firstWhere(
            (it) => it.added.any((row) => row.message.text == 'calm $number'),
          );
      calm.clients.single.say(':bob!u@h PRIVMSG #tea :calm $number');
      await arrived;
      return wait.elapsedMilliseconds;
    }

    final quiet = [for (var i = 0; i < 10; i++) await delivery(i)];
    loud.flood.send(50000);
    final wait = Stopwatch()..start();
    final flooded = [for (var i = 10; i < 30; i++) await delivery(i)];
    print('message of the calm server until it is saved');
    print('  alone: $quiet ms');
    print('  beside a flood: $flooded ms, within ${wait.elapsedMilliseconds}');
    await connections['loud']!.untilSaved(
      '#tea',
      (texts) => texts.lastOrNull == '49999',
    );
    print('  the flood of 50000 took ${wait.elapsedMilliseconds} ms');
  });
}

/// How long this isolate was busy, from how late a timer comes.
Future<String> _watch(Future<void> Function() work) async {
  final clock = Stopwatch()..start();
  var last = 0;
  var busy = 0;
  var worst = 0;
  final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final gap = clock.elapsedMicroseconds - last;
    last = clock.elapsedMicroseconds;
    if (gap > 2000) busy += gap - 1000;
    if (gap > worst) worst = gap;
  });
  await work();
  timer.cancel();
  return '${clock.elapsedMilliseconds} ms, busy ${busy ~/ 1000} ms, '
      'longest ${worst ~/ 1000} ms';
}

/// A server in an isolate of its own, so that we measure only the app.
Future<({int port, SendPort flood})> _startFlooder() async {
  final answers = ReceivePort();
  final isolate = await Isolate.spawn(_runFlooder, answers.sendPort);
  addTearDown(isolate.kill);
  final [port as int, flood as SendPort] = await answers.first as List<Object?>;
  return (port: port, flood: flood);
}

Future<void> _runFlooder(SendPort answers) async {
  final server = await ScriptedServer.start(stopsWithTest: false);
  final floods = ReceivePort();
  answers.send([server.port, floods.sendPort]);
  await for (final count in floods) {
    final lines = StringBuffer();
    for (var i = 0; i < (count as int); i++) {
      lines.write(':bob!u@h PRIVMSG #tea :$i\r\n');
    }
    server.clients.last.say('$lines');
  }
}
