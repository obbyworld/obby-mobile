import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';

void main() {
  for (final name in [
    '2026-12-31.mp3',
    '2026-12-31 23-59-59.mp3',
    '20261231_235959.mp4',
    '20261231235959.mp4',
    '31dec2026.ogg',
    'IMG_4711.jpg',
    '1984.mp3',
    '01.flac',
    '4711 (2).png',
    'cafe.wav',
    'cafe2026.wav',
    'facade-decade.png',
    'a380.jpg',
    'Dinner 1798728829091898719.mp3',
    '+4917012345678.amr',
    'voice-message-2026-03-14-093000.aac',
    'öäü.mp3',
    '猫.png',
  ]) {
    test('$name says something', () => expect(isNameOfHost(name), isFalse));
  }

  for (final name in [
    '',
    '1798728829091898719-8f7d8c2e.aac',
    '1798728829091898719.aac',
    '1798728829091898719',
    '1798728829091898719000000.aac',
    '1798728829091_8f7d.png',
    '1798728829.mp4',
    '8f7d8c2e.aac',
    '8F7D8C2E4B.PNG',
    '550e8400-e29b-41d4-a716-446655440000.mp3',
    'deadbeef-cafe-4bad-8bad-feedfacecafe.png',
    '{550e8400-e29b-41d4-a716-446655440000}.mp3',
    '9e107d9d372bb6826bd81d3542a419d6.webm',
    '9e107d9d372bb6826bd81d3542a419d6 (1).webm',
  ]) {
    test('"$name" is of a host', () => expect(isNameOfHost(name), isTrue));
  }
}
