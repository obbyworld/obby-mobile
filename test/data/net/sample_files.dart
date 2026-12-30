import 'dart:convert';
import 'dart:typed_data';

/// A real picture of one pixel.
final Uint8List onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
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

List<int> little24(int value) => [...little16(value), value >> 16 & 255];

Uint8List png(int width, int height, {int? frames}) => bytesOf([
  '\x89PNG\r\n\x1a\n',
  big32(13), 'IHDR', big32(width), big32(height), 8, 6, 0, 0, 0, big32(0), //
  if (frames != null) ...[
    big32(8), 'acTL', big32(frames), big32(0), big32(0), //
  ],
  big32(0), 'IDAT', big32(0), //
]);

Uint8List jpeg(int width, int height) => bytesOf([
  0xff, 0xd8, //
  0xff, 0xe0, 0, 4, 0, 0, //
  0xff, 0xff, 0xc2, 0, 11, 8, //
  if (width >> 0 == 0) 0 else height >> 8, height & 255, //
  width >> 8, width & 255, 1, 0, 0, 0,
]);

Uint8List gif(int width, int height, {int frames = 1, int frameWidth = 1}) =>
    bytesOf([
      'GIF89a',
      little16(width),
      little16(height),
      0x80,
      0,
      0,
      List.filled(6, 0),
      for (var i = 0; i < frames; i++) ...[
        0x21, 0xf9, 4, 0, 0, 0, 0, 0, //
        0x2c, little16(0), little16(0), little16(frameWidth), little16(1), 0,
        2, 2, 0x4c, 1, 0, //
      ],
      0x3b,
    ]);

Uint8List webp(int width, int height, {int frames = 1}) => bytesOf([
  'RIFF',
  little16(0),
  little16(0),
  'WEBP',
  'VP8X',
  little16(10),
  little16(0),
  little16(0),
  little16(0),
  little24(width - 1),
  little24(height - 1),
  for (var i = 0; i < frames; i++) ...[
    'ANMF', little16(3), little16(0), 1, 2, 3, 0, //
  ],
]);

Uint8List avif(int width, int height) => bytesOf([
  big32(16), 'ftypavif', big32(0),
  big32(20), 'ispe', big32(0), big32(width), big32(height), //
]);
