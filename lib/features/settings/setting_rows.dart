import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/ignore_list.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/features/settings/history_row.dart';
import 'package:obby_mobile/features/settings/language_row.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/features/settings/word_list_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';

/// Every row, in the order of the page.
List<SettingRow> settingRows(L10n l10n, Connections? connections) => [
  for (final setting in Setting.values) ?_rowOf(setting, l10n, connections),
  if (connections != null)
    HistoryRow(
      .history,
      l10n.settingsSavedHistory,
      connections,
      words: '${l10n.settingsClearHistory} delete erase storage size space',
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
  .highlightMentions => ToggleRow(
    .mentions,
    Setting.highlightMentions,
    l10n.settingsHighlight,
    about: l10n.settingsHighlightAbout,
    words: 'ping nick',
  ),
  .mentionWords => WordListRow(
    .mentions,
    Setting.mentionWords,
    l10n.settingsMentionWords,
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
    about: l10n.settingsShowEventsAbout,
    words: 'system activity noise',
  ),
  .showNickChanges => ToggleRow(
    .events,
    Setting.showNickChanges,
    l10n.settingsShowNicks,
    about: l10n.settingsShowNicksAbout,
    words: 'rename nickname',
    needs: Setting.showEvents,
  ),
  .showJoinsParts => ToggleRow(
    .events,
    Setting.showJoinsParts,
    l10n.settingsShowJoins,
    about: l10n.settingsShowJoinsAbout,
    words: 'enter leave',
    needs: Setting.showEvents,
  ),
  .showQuits => ToggleRow(
    .events,
    Setting.showQuits,
    l10n.settingsShowQuits,
    about: l10n.settingsShowQuitsAbout,
    words: 'leave',
    needs: Setting.showEvents,
  ),
  .showKicks => ToggleRow(
    .events,
    Setting.showKicks,
    l10n.settingsShowKicks,
    about: l10n.settingsShowKicksAbout,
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
    about: l10n.settingsIgnoreAbout,
    words: 'block mute hide filter person',
    read: ignorePatternOf,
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
    needs: Setting.keepHistory,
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
  .draft => null,
};

String _sizeText(int megabytes, L10n l10n) => megabytes < 1000
    ? l10n.settingsMegabytes(megabytes)
    : l10n.settingsGigabytes(megabytes ~/ 1000);
