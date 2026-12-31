import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Off while the system shows none of our notifications. It has no switch
/// before we know that, so that none turns by itself.
class NotificationsRow extends SettingRow {
  const new(super.group, super.title, {super.words});

  @override
  Widget build(BuildContext context) => _Switch(this);
}

class _Switch extends StatefulWidget {
  const new(this.row);

  final NotificationsRow row;

  @override
  State<_Switch> createState() => _SwitchState();
}

class _SwitchState extends State<_Switch> {
  late final ValueNotifier<bool> _isOn = context.read<ValueStore>().of(
    Setting.showNotifications,
  );
  late final AppLifecycleListener _lifecycle;
  bool? _isAllowed;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _ask);
    unawaited(_ask());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final isAllowed = await areNotificationsAllowed();
    if (mounted) setState(() => _isAllowed = isAllowed);
  }

  Future<void> _turnOn() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);
    final isAllowed = await allowNotifications();
    _isOn.value = isAllowed;
    if (mounted) setState(() => _isAllowed = isAllowed);
    if (isAllowed) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsNotificationsRefused)),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _isOn,
    builder: (_, isOn, _) => switch (_isAllowed) {
      null => ListTile(
        title: Text(widget.row.title),
        subtitle: widget.row.subtitle,
      ),
      final isAllowed => SwitchListTile(
        title: Text(widget.row.title),
        subtitle: widget.row.subtitle,
        value: isOn && isAllowed,
        onChanged: (wanted) =>
            wanted ? unawaited(_turnOn()) : _isOn.value = false,
      ),
    },
  );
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
