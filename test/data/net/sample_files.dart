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

Uint8List gif(int width, int height, {int frames = 1}) => bytesOf([
  'GIF89a',
  little16(width),
  little16(height),
  0x80,
  0,
  0,
  List.filled(6, 0),
  for (var i = 0; i < frames; i++) ...[
    0x21, 0xf9, 4, 0, 0, 0, 0, 0, //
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
