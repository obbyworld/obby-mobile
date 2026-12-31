import 'dart:convert';
import 'dart:typed_data';

/// A real picture of one pixel.
final Uint8List onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

/// Stored 8 wide and 4 high, with a note to turn it by a quarter.
final Uint8List turnedJpeg = base64Decode(
  '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/'
  '2wBDABsSFBcUERsXFhceHBsgKEIrKCUlKFE6PTBCYFVlZF9VXVtqeJmBanGQc1tdhbWGkJ6jq62r'
  'Z4C8ybqmx5moq6T/2wBDARweHigjKE4rK06kbl1upKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSk'
  'pKSkpKSkpKSkpKSkpKSkpKSkpKSkpKT/wAARCAAEAAgDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAA'
  'AAAAAAAAAAT/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFQEBAQAAAAAAAAAAAAAAAAAABAX/xAAU'
  'EQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIRAxEAPwCEAdYf/9k=',
);

Uint8List bytesOf(Iterable<Object> parts) {
  final bytes = BytesBuilder();
  for (final part in parts) {
    switch (part) {
      case final int byte:
        bytes.addByte(byte);
      case final String text:
        bytes.add(latin1.encode(text));
      case final List<int> more:
        bytes.add(more);
      default:
        throw ArgumentError.value(part);
    }
  }
  return bytes.takeBytes();
}

List<int> big32(int value) => [
  value >> 24 & 255, value >> 16 & 255, value >> 8 & 255, value & 255, //
];

List<int> little16(int value) => [value & 255, value >> 8 & 255];

Uint8List png(int width, int height) => bytesOf([
  '\x89PNG\r\n\x1a\n',
  big32(13), 'IHDR', big32(width), big32(height), 8, 6, 0, 0, 0, big32(0), //
  big32(0), 'IDAT', big32(0), //
]);

/// Each frame stays for [delay] hundredths of a second.
Uint8List gif(int width, int height, {int frames = 1, int delay = 0}) =>
    bytesOf([
      'GIF89a',
      little16(width),
      little16(height),
      0x80,
      0,
      0,
      List.filled(6, 0),
      for (var i = 0; i < frames; i++) ...[
        0x21, 0xf9, 4, 0, little16(delay), 0, 0, //
        0x2c, little16(0), little16(0), little16(1), little16(1), 0,
        2, 2, 0x4c, 1, 0, //
      ],
      0x3b,
    ]);

Uint8List avif(int width, int height) => bytesOf([
  big32(16), 'ftypavif', big32(0),
  big32(32), 'meta', big32(0),
  big32(20), 'ispe', big32(0), big32(width), big32(height), //
]);

/// Twenty milliseconds of silence.
const silence = [0xf8, 0xff, 0xfe];

final Uint8List opusHead = bytesOf([
  'OpusHead', 1, 1, little16(312), 0x80, 0xbb, 0, 0, 0, 0, 0, //
]);

/// One element of a WebM file. Without [size] it tells its own.
Uint8List webmElement(List<int> id, Iterable<Object> parts, {List<int>? size}) {
  final content = bytesOf(parts);
  return bytesOf([
    id,
    size ?? [0x10, ...big32(content.length).skip(1)],
    content,
  ]);
}

/// Says that nobody knows yet where an element ends, as a browser does while it
/// records.
const unknownSize = [0x01, 255, 255, 255, 255, 255, 255, 255];

Uint8List webmTrack({
  int number = 1,
  String codec = 'A_OPUS',
  Uint8List? head,
  Iterable<Object> more = const [],
}) => webmElement(
  [0xae],
  [
    webmElement([0xd7], [number]),
    webmElement([0x86], [codec]),
    webmElement([0x63, 0xa2], [head ?? opusHead]),
    ...more,
  ],
);

Uint8List webmBlock(List<int> packet, {int track = 1, int flags = 0x80}) =>
    webmElement([0xa3], [0x80 | track, 0, 0, flags, packet]);

/// What a browser records.
Uint8List webmSound({Iterable<Object>? tracks, Iterable<Object>? blocks}) =>
    bytesOf([
      webmElement(
        [0x1a, 0x45, 0xdf, 0xa3],
        [
          webmElement([0x42, 0x82], ['webm']),
        ],
      ),
      webmElement(
        [0x18, 0x53, 0x80, 0x67],
        size: unknownSize,
        [
          webmElement([0x16, 0x54, 0xae, 0x6b], tracks ?? [webmTrack()]),
          webmElement(
            [0x1f, 0x43, 0xb6, 0x75],
            size: unknownSize,
            [
              webmElement([0xe7], [0]),
              ...blocks ?? [for (var i = 0; i < 100; i++) webmBlock(silence)],
            ],
          ),
        ],
      ),
    ]);
