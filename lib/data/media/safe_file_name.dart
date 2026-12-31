import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/net/media_format.dart';

/// Sixty of the longest characters still fit where a name has 255 bytes.
const _longestStem = 60;
const _longestEnding = 12;

/// The [name] of a file made safe for a folder, with the ending of what the
/// file really is. One that we do not know keeps its own.
String safeFileName(String name, MediaFormat? format) {
  final clean = removeHidden(name).replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
  final dot = clean.lastIndexOf('.');
  final stem = (dot < 0 ? clean : clean.substring(0, dot))
      .replaceFirst(RegExp(r'^[.\s]+'), '')
      .trimRight();
  final short = String.fromCharCodes(stem.runes.take(_longestStem));
  final ending = switch (format) {
    null || MediaFormat.other when dot < 0 => '',
    null || MediaFormat.other => String.fromCharCodes(
      clean.runes.skip(dot).take(_longestEnding),
    ),
    MediaFormat.jpeg => '.jpg',
    _ => '.${format.name}',
  };
  return '${short.isEmpty ? format?.kind.name ?? 'file' : short}$ending';
}

final _onlyNumbers = RegExp(r'^[\da-f\s._~(){}-]*$');
final _uuid = RegExp(r'[\da-f]{8}(-[\da-f]{4}){3}-[\da-f]{12}');
final _longNumber = RegExp(r'^\d{10,}$');
final _date = RegExp(
  r'^(19|20)\d\d(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])(\d{4}|\d{6})$',
);

/// Letters and digits that take turns, unlike in cafe2026.
final _hash = RegExp(r'\d[a-f]+\d+[a-f]|[a-f]\d+[a-f]+\d');

/// Whether only a file host can have picked this [name], since nobody reads
/// anything in it: a long number, a hash or a UUID.
bool isNameOfHost(String name) {
  final dot = name.lastIndexOf('.');
  final stem = (dot < 0 ? name : name.substring(0, dot)).toLowerCase();
  if (stem.isEmpty) return true;
  if (!_onlyNumbers.hasMatch(stem)) return false;
  return _uuid.hasMatch(stem) ||
      stem
          .split(RegExp(r'[^\da-f]'))
          .any(
            (part) =>
                part.length >= 8 && _hash.hasMatch(part) ||
                _longNumber.hasMatch(part) && !_date.hasMatch(part),
          );
}

/// How the names of voice messages start, ours and those of other clients.
const voiceMessage = 'voice-message';

/// The time of now, for the names of files that we make. It tells nobody in
/// which time zone the reader is.
String timeForName() => DateTime.timestamp()
    .toIso8601String()
    .split('.')
    .first
    .replaceFirst('T', '-')
    .replaceAll(':', '');
