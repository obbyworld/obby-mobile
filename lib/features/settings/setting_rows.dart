import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart'
    show TextEditingController, ThemeMode;
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/features/settings/history_row.dart';
import 'package:obby_mobile/features/settings/language_row.dart';
import 'package:obby_mobile/features/settings/notifications_row.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/features/settings/word_list_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';

/// Every row, in the order of the page.
List<SettingRow> settingRows(
  L10n l10n,
  Connections? connections, {
  required TextEditingController Function(Setting<Object> setting) typedIn,
}) => [
  for (final setting in Setting.values)
    ?_rowOf(setting, l10n, connections, typedIn),
  if (connections != null)
    HistoryRow(
      .history,
      l10n.settingsSavedHistory,
      connections,
      words: '${l10n.settingsClearHistory} delete erase storage size space',
    ),
  NotificationSoundRow(
    .notifications,
    l10n.settingsNotificationSound,
    words: 'ringtone silent badge',
  ),
  LanguageRow(
    .appearance,
    l10n.settingsLanguage,
    about: l10n.settingsLanguageAbout,
    words: 'locale translation',
  ),
];

/// The row of [setting], or null for what the reader changes elsewhere.
SettingRow? _rowOf(
  Setting<Object> setting,
  L10n l10n,
  Connections? connections,
  TextEditingController Function(Setting<Object> setting) typedIn,
) => switch (setting) {
  .theme => ChoiceRow(
    .appearance,
    Setting.theme,
    l10n.settingsTheme,
    words: 'color night mode',
    describe: (theme) => (
      name: switch (theme) {
        ThemeMode.system => l10n.settingsThemeSystem,
        ThemeMode.light => l10n.settingsThemeLight,
        ThemeMode.dark => l10n.settingsThemeDark,
      },
      about: '',
    ),
  ),
  .awayMessage => TextRow(
    .statusMessages,
    Setting.awayMessage,
    l10n.settingsAwayMessage,
    about: l10n.settingsAwayMessageAbout,
    words: 'afk busy status',
  ),
  .quitMessage => TextRow(
    .statusMessages,
    Setting.quitMessage,
    l10n.settingsQuitMessage,
    about: l10n.settingsQuitMessageAbout,
    words: 'leave bye goodbye',
  ),
  .showNotifications => NotificationsRow(
    .notifications,
    l10n.settingsShowNotifications,
    connections?.push,
    words: 'alert push sound badge',
  ),
  .stayConnected when defaultTargetPlatform == .android => ToggleRow(
    .notifications,
    Setting.stayConnected,
    l10n.settingsStayConnected,
    about: l10n.settingsStayConnectedAbout,
    words: 'background online always reconnect battery',
  ),
  .highlightMentions => ToggleRow(
    .notifications,
    Setting.highlightMentions,
    l10n.settingsHighlight,
    words: 'ping nick',
  ),
  .mentionWords => WordListRow(
    .notifications,
    Setting.mentionWords,
    l10n.settingsMentionWords,
    typed: typedIn(setting),
    about: l10n.settingsMentionWordsAbout,
    words: 'keyword ping alert',
  ),
  .sendTyping => ToggleRow(
    .chat,
    Setting.sendTyping,
    l10n.settingsTyping,
    about: l10n.settingsTypingAbout,
    words: 'indicator privacy',
  ),
  .swipeToReply => ToggleRow(
    .chat,
    Setting.swipeToReply,
    l10n.settingsSwipe,
    about: l10n.settingsSwipeAbout,
    words: 'gesture quote answer',
  ),
  .renderMarkdown => ToggleRow(
    .chat,
    Setting.renderMarkdown,
    l10n.settingsMarkdown,
    about: l10n.settingsMarkdownAbout,
    words: 'bold italic code rich text',
  ),
  .showMotd => ToggleRow(
    .chat,
    Setting.showMotd,
    l10n.settingsMotd,
    words: 'motd welcome rules',
  ),
  .showEvents => ToggleRow(
    .events,
    Setting.showEvents,
    l10n.settingsShowEvents,
    words: 'system activity noise',
  ),
  .showNickChanges => ToggleRow(
    .events,
    Setting.showNickChanges,
    l10n.settingsShowNicks,
    words: 'rename nickname',
    needs: Setting.showEvents,
  ),
  .showJoinsParts => ToggleRow(
    .events,
    Setting.showJoinsParts,
    l10n.settingsShowJoins,
    words: 'enter leave',
    needs: Setting.showEvents,
  ),
  .showQuits => ToggleRow(
    .events,
    Setting.showQuits,
    l10n.settingsShowQuits,
    words: 'leave',
    needs: Setting.showEvents,
  ),
  .showKicks => ToggleRow(
    .events,
    Setting.showKicks,
    l10n.settingsShowKicks,
    words: 'ban remove',
    needs: Setting.showEvents,
  ),
  .multilineInput => ToggleRow(
    .chat,
    Setting.multilineInput,
    l10n.settingsMultiline,
    about: l10n.settingsMultilineAbout,
    words: 'newline enter',
  ),
  .newLineOnShiftEnter => ToggleRow(
    .chat,
    Setting.newLineOnShiftEnter,
    l10n.settingsShiftEnter,
    about: l10n.settingsShiftEnterAbout,
    words: 'keyboard newline send',
    needs: Setting.multilineInput,
  ),
  .ignoreList => WordListRow(
    .privacy,
    Setting.ignoreList,
    l10n.settingsIgnoreList,
    typed: typedIn(setting),
    about: l10n.settingsIgnoreAbout,
    words: 'block mute hide filter person',
    read: _ignoreMaskOf,
    invalid: l10n.settingsIgnoreInvalid,
  ),
  .mediaLevel => ChoiceRow(
    .privacy,
    Setting.mediaLevel,
    l10n.settingsMedia,
    words: 'image picture photo video embed',
    describe: (level) => switch (level) {
      MediaLevel.off => (
        name: l10n.settingsMediaOff,
        about: l10n.settingsMediaOffAbout,
      ),
      MediaLevel.safe => (
        name: l10n.settingsMediaSafe,
        about: l10n.settingsMediaSafeAbout,
      ),
      MediaLevel.trustedSources => (
        name: l10n.settingsMediaTrusted,
        about: l10n.settingsMediaTrustedAbout,
      ),
      MediaLevel.external => (
        name: l10n.settingsMediaAll,
        about: l10n.settingsMediaAllAbout,
      ),
    },
  ),
  .echoCancellation => ToggleRow(
    .calls,
    Setting.echoCancellation,
    l10n.settingsEcho,
    about: l10n.settingsEchoAbout,
    words: 'microphone voice',
  ),
  .noiseSuppression => ToggleRow(
    .calls,
    Setting.noiseSuppression,
    l10n.settingsNoise,
    about: l10n.settingsNoiseAbout,
    words: 'microphone voice',
  ),
  .autoGain => ToggleRow(
    .calls,
    Setting.autoGain,
    l10n.settingsAutoGain,
    about: l10n.settingsAutoGainAbout,
    words: 'microphone voice volume',
  ),
  .keepHistory => ToggleRow(
    .history,
    Setting.keepHistory,
    l10n.settingsKeepHistory,
    about: l10n.settingsKeepHistoryAbout,
    words: 'save log offline scrollback storage',
  ),
  .historyLimitMb => ChoiceRow(
    .history,
    Setting.historyLimitMb,
    l10n.settingsHistoryLimit,
    about: l10n.settingsHistoryLimitAbout,
    words: 'storage size space',
    describe: (size) => (name: _sizeText(size, l10n), about: ''),
    confirm: (context, size) async {
      await connections?.measureHistory();
      final used = connections?.historyBytes.value ?? 0;
      if (used <= size * 1024 * 1024) return true;
      return context.mounted &&
          await confirmDestructive(
            context,
            title: l10n.settingsLowerLimitTitle,
            message: l10n.settingsLowerLimitAbout(_sizeText(size, l10n)),
            action: l10n.chatDelete,
          );
    },
  ),
  .stayConnected ||
  .cameraFacing ||
  .pushCarrier ||
  .sentAnswers ||
  .heldAnswers ||
  .muted ||
  .recentEmojis ||
  .emojiTone ||
  .servers ||
  .openServer ||
  .listWidth ||
  .serverName ||
  .host ||
  .port ||
  .isSecure ||
  .webSocketPath ||
  .allowsPlainText ||
  .keysMark ||
  .acceptedCertificate ||
  .callRelays ||
  .allowsDirectCalls ||
  .stsHost ||
  .stsPort ||
  .stsUntilMs ||
  .casemapping ||
  .channelPrefixes ||
  .nick ||
  .account ||
  .usesToken ||
  .tokenIssuer ||
  .tokenClientId ||
  .tokenScopes ||
  .tokenProvider ||
  .unverifiedAccount ||
  .realName ||
  .isEnabled ||
  .bouncer ||
  .bouncerNetwork ||
  .accentColour ||
  .dismissedStrips ||
  .icon ||
  .fileHosts ||
  .joinedChannels ||
  .channelTree ||
  .pinnedChats ||
  .showsPrivateChats ||
  .openChat ||
  .scrollPosition ||
  .closedAtMs ||
  .picking ||
  .draft ||
  .outgoing => null,
};

String _sizeText(int megabytes, L10n l10n) => megabytes < 1000
    ? l10n.settingsMegabytes(megabytes)
    : l10n.settingsGigabytes(megabytes ~/ 1000);

/// The mask for what the reader typed, or null when it would never match. A
/// nick alone stands for everybody who uses it.
String? _ignoreMaskOf(String typed) {
  final mask = typed.trim();
  if (RegExp(r'^[^\s!@]+$').hasMatch(mask)) return '$mask!*@*';
  return RegExp(r'^[^\s!@]+![^\s!@]+@[^\s!@]+$').hasMatch(mask) ? mask : null;
}
