import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';

/// A topic or a status on one line, without its codes.
String shownText(String text) =>
    removeHidden(RawText(text, mostCharacters: 160, mostLines: 1).text).trim();

Map<String, String> metadataOf(TargetSummary target) => target.isChannel
    ? target.channelMetadata
    : target.person?.metadata ?? const {};

String titleOf(TargetSummary target) =>
    displayNameIn(metadataOf(target)) ??
    shownName(
      target.isChannel
          ? target.name.replaceFirst(RegExp(r'^[#^$](?=.)'), '')
          : target.name,
    );

/// The real name of a chat that calls itself something else. We always show
/// it, so nobody can pose as another channel or person.
String? realNameOf(TargetSummary target) =>
    displayNameIn(metadataOf(target)) == null ? null : shownName(target.name);

/// The second line.
String detailOf(TargetSummary target) => [
  realNameOf(target) ?? shownText(target.person?.realname ?? ''),
  shownText(target.topic ?? ''),
  shownText(_statusOf(target) ?? ''),
].where((part) => part.isNotEmpty).join(' · ');

/// Whether there may be a second line, without the work of cleaning its text.
bool hasDetail(TargetSummary target) => [
  metadataOf(target)['display-name'],
  target.person?.realname,
  target.topic,
  _statusOf(target),
].any((part) => part != null && part.isNotEmpty);

String? _statusOf(TargetSummary target) =>
    target.person?.away ?? metadataOf(target)['status'];

String nameOf(LocalUser me) => displayNameIn(me.metadata) ?? shownName(me.nick);

IconData channelIconOf(TargetSummary channel) => switch (channel.callKind) {
  null => Icons.tag_rounded,
  VoiceRoomKind.publish => Icons.volume_up_rounded,
  VoiceRoomKind.stream => Icons.screen_share_rounded,
};

bool needsKey(TargetSummary channel) => channel.modes.containsKey('k');

/// Null when the server has not told us whether they are here.
Presence? presenceOf(Person? person, Watched? watched) {
  if (watched?.online == false) return Presence.offline;
  if (person?.away != null) return Presence.away;
  return person == null && watched == null ? null : Presence.online;
}
