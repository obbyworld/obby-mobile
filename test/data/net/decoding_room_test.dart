import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/net/decoding_room.dart';
import 'package:obby_mobile/data/net/media_format.dart';

void main() {
  late DecodingRoom room;
  late List<Completer<void>> running;

  setUp(() {
    room = DecodingRoom();
    running = [];
  });

  Future<void> decode(MediaFormat format, Size? size) =>
      room.run(format, size, () {
        final work = Completer<void>();
        running.add(work);
        return work.future;
      });

  for (final (name, format, size, atOnce) in [
    (
      'large ones wait for each other',
      MediaFormat.png,
      const Size(8000, 5000),
      1,
    ),
    ('as do those of unknown size', MediaFormat.png, null, 1),
    ('photos in HEIC as well', MediaFormat.heic, const Size(4032, 3024), 1),
    ('two of half the size do not', MediaFormat.png, const Size(4000, 5000), 2),
    ('and small ones never do', MediaFormat.heic, const Size(1000, 800), 4),
  ]) {
    test(name, () async {
      for (var i = 0; i < 4; i++) {
        unawaited(decode(format, size));
      }
      for (var done = 0; done < 4; done++) {
        await pumpEventQueue();
        expect(running, hasLength((done + atOnce).clamp(0, 4)));
        running[done].complete();
      }
    });
  }

  test('the photos that phones take fit', () {
    expect(mostPixelsOf(MediaFormat.jpeg), greaterThan(8160 * 6144));
    expect(mostPixelsOf(MediaFormat.heic), greaterThan(4032 * 3024));
  });

  test('one that fails makes room as well', () async {
    final broken = decode(MediaFormat.png, null);
    final next = decode(MediaFormat.png, null);
    await pumpEventQueue();
    running.single.completeError(StateError('broken'));
    await expectLater(broken, throwsStateError);
    await pumpEventQueue();
    running.last.complete();
    await next;
  });
}
