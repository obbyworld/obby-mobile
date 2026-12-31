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
    null when dot < 0 => '',
    null => String.fromCharCodes(clean.runes.skip(dot).take(_longestEnding)),
    MediaFormat.jpeg => '.jpg',
    _ => '.${format.name}',
  };
  return '${short.isEmpty ? format?.kind.name ?? 'file' : short}$ending';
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
