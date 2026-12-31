import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// A page of the settings.
enum SettingGroup {
  appearance(Icons.palette_outlined),
  chat(Icons.chat_bubble_outline_rounded),
  mentions(Icons.alternate_email_rounded),
  events(Icons.event_note_outlined),
  statusMessages(Icons.nightlight_outlined),
  calls(Icons.call_outlined),
  privacy(Icons.shield_outlined),
  history(Icons.history_rounded);

  new(this.icon);

  final IconData icon;

  String titleIn(L10n l10n) => switch (this) {
    appearance => l10n.settingsAppearance,
    chat => l10n.settingsChat,
    mentions => l10n.settingsMentions,
    events => l10n.settingsEvents,
    statusMessages => l10n.settingsStatusMessages,
    calls => l10n.settingsCalls,
    privacy => l10n.settingsPrivacy,
    history => l10n.settingsHistory,
  };
}
