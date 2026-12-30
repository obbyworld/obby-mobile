import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';

enum Presence { online, away, offline }

/// The icon a channel gets, from the prefix that makes it a call room.
VoiceRoomKind? roomKindOf(TargetSummary channel) => switch (channel.name) {
  final name when name.startsWith('^') => VoiceRoomKind.publish,
  final name when name.startsWith(r'$') => VoiceRoomKind.stream,
  _ => null,
};

/// A topic or a status on one line, without its codes.
String shownText(String text) =>
    removeHidden(RawText(text, mostCharacters: 160, mostLines: 1).text).trim();

String? _displayName(Map<String, String> metadata) =>
    switch (shownName(metadata['display-name'] ?? '')) {
      '' => null,
      final name => name,
    };

String titleOf(TargetSummary target) =>
    _displayName(target.metadata) ??
    shownName(
      target.isChannel
          ? target.name.replaceFirst(RegExp(r'^[#^$](?=.)'), '')
          : target.name,
    );

/// The real name of a chat that calls itself something else. We always show
/// it, so nobody can pose as another channel or person.
String? realNameOf(TargetSummary target) =>
    _displayName(target.metadata) == null ? null : shownName(target.name);

/// The second line.
String detailOf(TargetSummary target, {Person? person}) => [
  realNameOf(target) ?? shownText(person?.realname ?? ''),
  shownText(target.topic ?? ''),
  shownText(_statusOf(target, person) ?? ''),
].where((part) => part.isNotEmpty).join(' · ');

/// Whether there may be a second line, without the work of cleaning its text.
bool hasDetail(TargetSummary target, {Person? person}) => [
  target.metadata['display-name'],
  person?.realname,
  target.topic,
  _statusOf(target, person),
].any((part) => part != null && part.isNotEmpty);

String? _statusOf(TargetSummary target, Person? person) =>
    person?.away ?? target.metadata['status'];

String nameOf(LocalUser me) => _displayName(me.metadata) ?? shownName(me.nick);

bool needsKey(TargetSummary channel) => channel.modes.containsKey('k');

/// Null when the server has not told us whether they are here.
Presence? presenceOf(Person? person, Watched? watched) {
  if (watched?.online == false) return Presence.offline;
  if (person?.away != null) return Presence.away;
  return person == null && watched == null ? null : Presence.online;
}
