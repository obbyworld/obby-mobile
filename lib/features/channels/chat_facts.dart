import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';

enum Presence { online, away, offline }

/// The icon a channel gets, from the prefix that makes it a call room.
VoiceRoomKind? roomKindOf(TargetSummary channel) => switch (channel.name) {
  final name when name.startsWith('^') => VoiceRoomKind.publish,
  final name when name.startsWith(r'$') => VoiceRoomKind.stream,
  _ => null,
};

/// The codes for bold, colours and the like, other control characters, and the
/// marks that turn the direction of the text after them.
final _controls = RegExp(
  r'\x03(?:\d{1,2}(?:,\d{1,2})?)?|\x04(?:[0-9a-fA-F]{6})?'
  r'|[\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]',
);

/// Network text as a row, a sheet and a screen reader can show it.
String _plain(String text) =>
    text.replaceAll(_controls, '').characters.take(300).string.trim();

String? _displayName(Map<String, String> metadata) =>
    switch (_plain(metadata['display-name'] ?? '')) {
      '' => null,
      final name => name,
    };

String titleOf(TargetSummary target) =>
    _displayName(target.metadata) ??
    (target.isChannel
        ? target.name.replaceFirst(RegExp(r'^[#^$](?=.)'), '')
        : target.name);

/// The second line. A chat that calls itself something else shows its real
/// name first, so nobody can pose as another channel or person.
String detailOf(TargetSummary target, {Person? person}) => [
  if (_displayName(target.metadata) != null) target.name else ?person?.realname,
  ?target.topic,
  ?person?.away ?? target.metadata['status'],
].map(_plain).where((part) => part.isNotEmpty).join(' · ');

String nameOf(LocalUser me) => _displayName(me.metadata) ?? me.nick;

bool needsKey(TargetSummary channel) => channel.modes.containsKey('k');

/// Null when the server has not told us whether they are here.
Presence? presenceOf(Person? person, Watched? watched) {
  if (watched?.online == false) return Presence.offline;
  if (person?.away != null) return Presence.away;
  return person == null && watched == null ? null : Presence.online;
}
