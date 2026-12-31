import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Stays off when the system shows none of our notifications.
class NotificationsRow extends SettingRow {
  const new(super.group, super.title, {super.words});

  @override
  Widget build(BuildContext context) {
    final isOn = context.read<ValueStore>().of(Setting.showNotifications);
    return ValueListenableBuilder(
      valueListenable: isOn,
      builder: (context, value, _) => SwitchListTile(
        title: Text(title),
        subtitle: subtitle,
        value: value,
        onChanged: (wanted) =>
            wanted ? unawaited(_turnOn(context, isOn)) : isOn.value = false,
      ),
    );
  }

  static Future<void> _turnOn(
    BuildContext context,
    ValueNotifier<bool> isOn,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);
    isOn.value = await allowNotifications();
    if (isOn.value) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsNotificationsRefused)),
    );
  }
}

/// The system keeps the sound of our notifications, so this only leads there.
class NotificationSoundRow extends SettingRow {
  const new(super.group, super.title, {super.words});

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    trailing: const Icon(Icons.open_in_new_rounded),
    onTap: () => unawaited(
      openNotificationSettings(kind: L10n.of(context).notificationKind),
    ),
  );
}
