import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

const floodMode = 'obsidianirc/floodprot';
const floodProfileMode = 'obsidianirc/floodprot-profile';

/// What the server sets itself.
const _automatic = {
  'obsidianirc/issecure',
  'obsidianirc/isregistered',
  'obsidianirc/delayjoin-rejoinhide',
};

/// What only the staff of a server may change.
const _forStaff = {'permanent', 'obsidianirc/operonly'};

enum ModeGroup { basics, flood, filters, behavior, access, properties }

/// Whether the reader can change [mode] in a form. A list and a rank have
/// places of their own.
bool isInForm(NamedMode mode, {required bool isStaff}) =>
    switch (mode.kind) {
      .flag || .parameter || .parameterWhenSet => true,
      .list || .membership => false,
    } &&
    !_automatic.contains(mode.name) &&
    (isStaff || !_forStaff.contains(mode.name));

/// What to call a mode. A server can have any others, which we only know by
/// their names.
({ModeGroup group, String title, String about}) wordsOf(
  NamedMode mode,
  L10n l10n,
) => switch (mode.name) {
  floodMode => (group: .flood, title: l10n.channelModeFlood, about: ''),
  floodProfileMode => (
    group: .flood,
    title: l10n.channelModeFloodProfile,
    about: '',
  ),
  'limit' => (
    group: .basics,
    title: l10n.channelModeLimit,
    about: l10n.channelModeLimitAbout,
  ),
  'inviteonly' => (
    group: .basics,
    title: l10n.channelModeInviteOnly,
    about: l10n.channelModeInviteOnlyAbout,
  ),
  'key' => (
    group: .basics,
    title: l10n.channelModeKey,
    about: l10n.channelModeKeyAbout,
  ),
  'moderated' => (
    group: .basics,
    title: l10n.channelModeModerated,
    about: l10n.channelModeModeratedAbout,
  ),
  'secret' => (
    group: .basics,
    title: l10n.channelModeSecret,
    about: l10n.channelModeSecretAbout,
  ),
  'topiclock' => (
    group: .basics,
    title: l10n.channelModeTopicLock,
    about: l10n.channelModeTopicLockAbout,
  ),
  'noextmsg' => (
    group: .basics,
    title: l10n.channelModeNoOutside,
    about: l10n.channelModeNoOutsideAbout,
  ),
  'obsidianirc/nocolor' => (
    group: .filters,
    title: l10n.channelModeNoColor,
    about: l10n.channelModeNoColorAbout,
  ),
  'obsidianirc/stripcolor' => (
    group: .filters,
    title: l10n.channelModeStripColor,
    about: l10n.channelModeStripColorAbout,
  ),
  'obsidianirc/censor' => (
    group: .filters,
    title: l10n.channelModeCensor,
    about: l10n.channelModeCensorAbout,
  ),
  'noctcp' => (
    group: .filters,
    title: l10n.channelModeNoCtcp,
    about: l10n.channelModeNoCtcpAbout,
  ),
  'obsidianirc/delayjoin' => (
    group: .behavior,
    title: l10n.channelModeDelayJoin,
    about: l10n.channelModeDelayJoinAbout,
  ),
  'obsidianirc/noknock' => (
    group: .behavior,
    title: l10n.channelModeNoKnock,
    about: l10n.channelModeNoKnockAbout,
  ),
  'obsidianirc/nonickchange' => (
    group: .behavior,
    title: l10n.channelModeNoNickChange,
    about: l10n.channelModeNoNickChangeAbout,
  ),
  'obsidianirc/nokick' => (
    group: .behavior,
    title: l10n.channelModeNoKick,
    about: l10n.channelModeNoKickAbout,
  ),
  'obsidianirc/nonotice' => (
    group: .behavior,
    title: l10n.channelModeNoNotice,
    about: l10n.channelModeNoNoticeAbout,
  ),
  'obsidianirc/noinvite' => (
    group: .behavior,
    title: l10n.channelModeNoInvite,
    about: l10n.channelModeNoInviteAbout,
  ),
  'regonly' => (
    group: .access,
    title: l10n.channelModeRegisteredOnly,
    about: l10n.channelModeRegisteredOnlyAbout,
  ),
  'obsidianirc/regonlyspeak' => (
    group: .access,
    title: l10n.channelModeRegisteredSpeak,
    about: l10n.channelModeRegisteredSpeakAbout,
  ),
  'secureonly' => (
    group: .access,
    title: l10n.channelModeSecureOnly,
    about: l10n.channelModeSecureOnlyAbout,
  ),
  'obsidianirc/operonly' => (
    group: .access,
    title: l10n.channelModeOperOnly,
    about: l10n.channelModeOperOnlyAbout,
  ),
  'private' => (
    group: .properties,
    title: l10n.channelModePrivate,
    about: l10n.channelModePrivateAbout,
  ),
  'permanent' => (
    group: .properties,
    title: l10n.channelModePermanent,
    about: l10n.channelModePermanentAbout,
  ),
  'obsidianirc/history' => (
    group: .properties,
    title: l10n.channelModeHistory,
    about: l10n.channelModeHistoryAbout,
  ),
  'obsidianirc/link' => (
    group: .properties,
    title: l10n.channelModeLink,
    about: l10n.channelModeLinkAbout,
  ),
  final name => (
    group: .properties,
    title: l10n.channelSettingsMode(
      name == mode.letter ? '+$name' : shownName(name),
    ),
    about: '',
  ),
};

String titleOf(ModeGroup group, L10n l10n) => switch (group) {
  .basics => l10n.channelSettingsGeneral,
  .flood => l10n.channelSettingsFlood,
  .filters => l10n.channelSettingsFilters,
  .behavior => l10n.channelSettingsBehavior,
  .access => l10n.channelSettingsAccess,
  .properties => l10n.channelSettingsProperties,
};

/// The presets that a server with [floodProfileMode] comes with.
Map<String, String> floodProfiles(L10n l10n) => {
  'very-relaxed': l10n.channelFloodVeryRelaxed,
  'relaxed': l10n.channelFloodRelaxed,
  'normal': l10n.channelFloodNormal,
  'strict': l10n.channelFloodStrict,
  'very-strict': l10n.channelFloodVeryStrict,
};

/// Seconds of silence after each message, the way [floodMode] spells it.
final _slowness = RegExp(r'^\[1t#d\d*\]:(\d+)$');

/// Null when [flood] says something else than how slow the channel is.
int? slownessIn(String flood) =>
    flood.isEmpty ? 0 : int.tryParse(_slowness.firstMatch(flood)?[1] ?? '');

String spellSlowness(int seconds) => seconds == 0 ? '' : '[1t#d]:$seconds';
