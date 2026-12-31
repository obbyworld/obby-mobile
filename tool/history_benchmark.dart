import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/db/history_store.dart';

const _messages = 200000;
const _batch = 200;
const _runs = 20;
const _firstMs = 1750000000000;
const _stepMs = 60000;
const NetworkKey _network = (
  address: 'irc.example.org:6697',
  login: 'ada',
  bouncerNetwork: '',
);
const ChatKey _busy = (network: _network, target: '#busy');

final _random = Random(1);
final List<String> _vocabulary = [
  for (var i = 0; i < 20000; i++)
    String.fromCharCodes([
      for (var j = 0; j < 3 + _random.nextInt(8); j++) 97 + _random.nextInt(26),
    ]),
];

/// Times the saved history with 200,000 messages, 120,000 of them in one chat.
Future<void> main() async {
  final folder = Directory.systemTemp.createTempSync('history_benchmark');
  final file = File('${folder.path}/history.db');
  final store = await HistoryStore.open(file);
  try {
    await _benchmark(store, file);
  } finally {
    await store.closeForAll();
    folder.deleteSync(recursive: true);
  }
}

Future<void> _benchmark(HistoryStore store, File file) async {
  var next = 0;
  Future<void> writeBatch() {
    final target = next % 5 < 3 ? '#busy' : '#quiet${next % 97}';
    return _write(store, target, next++);
  }

  final writes = <int>[];
  final watch = Stopwatch()..start();
  while (next < _messages ~/ _batch) {
    watch.reset();
    await writeBatch();
    writes.add(watch.elapsedMicroseconds);
  }
  _report('write a batch of 200', writes);
  stdout.writeln('file size ${file.lengthSync() ~/ (1 << 20)} MB');

  final read = store.read;
  int anyTime() =>
      _firstMs + (_random.nextDouble() * _messages * _stepMs).toInt();

  Future<void> time(String name, Future<void> Function() action) =>
      _time(name, action);

  await time('open at the newest', () => read.window(_busy));
  await time(
    'jump to a date',
    () async =>
        await read.window(_busy, at: await read.placeFrom(_busy, anyTime())),
  );
  await time(
    'page back 100, any depth',
    () => read.before(_busy, (timeMs: anyTime(), id: 0)),
  );
  await time('days for the scrubber', () => read.days(_busy));
  await time('unread of all chats', () => read.summaries(_network));
  for (final (name, search) in [
    ('a common word', const HistorySearch(text: 'common')),
    (
      'a common word in a chat',
      const HistorySearch(text: 'common', chat: _busy),
    ),
    ('a rare word', const HistorySearch(text: 'rareword')),
    ('two common words', const HistorySearch(text: 'common usual')),
    ('one letter', const HistorySearch(text: 'a')),
    ('a sender', const HistorySearch(from: 'nick7')),
    ('nothing found', const HistorySearch(text: 'zzzzzzzzzz')),
  ]) {
    await time('search $name', () => read.search(search));
  }

  final writing = Stream<void>.periodic(const Duration(milliseconds: 5))
      .asyncMap((_) => writeBatch())
      .listen((_) {});
  await time('open while writing', () => read.window(_busy));
  await writing.cancel();

  await _time('delete the busy chat', () => store.write.clearChat(_busy), 1);
  await _time('clear everything', store.write.clearEverything, 1);
}

Future<void> _write(HistoryStore store, String target, int batch) =>
    store.write.apply([
      ChatWrites(
        (network: _network, target: target),
        messages: [
          for (var i = 0; i < _batch; i++) _message(batch * _batch + i),
        ],
      ),
    ], applyEdit: (message, _) => message);

ChatMessage _message(int index) => ChatMessage(
  key: MessageKey(timeMs: _firstMs + index * _stepMs, seq: index),
  msgid: 'msgid-${index.toRadixString(36).padLeft(18, '0')}',
  sender: 'nick${_random.nextInt(50)}',
  kind: const MessageKindPrivmsg(),
  text: [
    if (index.isEven) 'common',
    if (index % 3 == 0) 'usual',
    if (index % 40000 == 0) 'rareword',
    for (var i = 0; i < 4 + _random.nextInt(16); i++)
      _vocabulary[_random.nextInt(_vocabulary.length)],
  ].join(' '),
  account: 'account',
  mentionsMe: index % 500 == 0,
  ignored: false,
  tags: const {},
  historical: false,
  own: false,
  pushed: false,
  reactions: const {},
);

Future<void> _time(
  String name,
  Future<void> Function() action, [
  int runs = _runs,
]) async {
  var longestStall = 0;
  final sinceTick = Stopwatch()..start();
  final ticker = Timer.periodic(const Duration(milliseconds: 1), (_) {
    longestStall = max(longestStall, sinceTick.elapsedMicroseconds);
    sinceTick.reset();
  });
  final times = <int>[];
  for (var run = 0; run < runs; run++) {
    final watch = Stopwatch()..start();
    await action();
    times.add(watch.elapsedMicroseconds);
  }
  ticker.cancel();
  _report(name, times, longestStall);
}

void _report(String name, List<int> times, [int? longestStall]) {
  String ms(int micros) => (micros / 1000).toStringAsFixed(1).padLeft(7);
  times.sort();
  stdout.writeln(
    '${name.padRight(32)} median ${ms(times[times.length ~/ 2])} ms, '
    'slowest ${ms(times.last)} ms'
    '${longestStall == null ? '' : ', caller busy ${ms(longestStall)} ms'}',
  );
}
