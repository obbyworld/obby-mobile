import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';
import 'package:obby_mobile/engine/push_registrations.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// The switch, and who brings them while the app is closed. It is off
/// while the system shows none of our notifications, and not there before we
/// know that, so that it never turns by itself.
class NotificationsRow extends SettingRow {
  const new(super.group, super.title, this.push, {super.words});

  /// Null until the app has started.
  final PushRegistrations? push;

  @override
  Widget build(BuildContext context) => _Notifications(this);
}

class _Notifications extends StatefulWidget {
  const new(this.row);

  final NotificationsRow row;

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  late final ValueStore _values = context.read();
  late final ValueNotifier<bool> _isOn = _values.of(Setting.showNotifications);
  late final ValueNotifier<String> _carrier = _values.of(Setting.pushCarrier);
  late final ValueNotifier<bool> _stays = _values.of(Setting.stayConnected);
  late final AppLifecycleListener _lifecycle;
  bool? _isAllowed;

  /// The names of the apps that can bring a push, by their packages. Those of
  /// the reader come first.
  Map<String, String> _carriers = const {};

  /// Our own part for it, which has Google do that.
  static const _google = 'Google';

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
    final carriers = [
      for (final package
          in await PushRegistrations.platform?.getDistributors(const []) ??
              const <String>[])
        (package: package, name: await nameOfApp(package)),
    ].sortedBy<num>((it) => it.name == null ? 1 : 0);
    if (!mounted) return;
    setState(() {
      _isAllowed = isAllowed;
      _carriers = {
        for (final (:package, :name) in carriers)
          package: name == null ? _google : shownName(name),
      };
    });
  }

  Future<void> _turnOn() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);
    final isAllowed = await allowNotifications();
    // The row named this one.
    if (isAllowed && _carrier.value.isEmpty) {
      _carrier.value = _carriers.keys.firstOrNull ?? '';
    }
    _isOn.value = isAllowed;
    if (mounted) setState(() => _isAllowed = isAllowed);
    if (isAllowed) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsNotificationsRefused)),
    );
  }

  Future<void> _choose() async {
    final l10n = L10n.of(context);
    final chosen = await chooseOne(
      context,
      title: l10n.settingsPushSource,
      options: [..._carriers.keys, PushRegistrations.noCarrier],
      current: _carrier.value,
      describe: (carrier) => (
        name: _carriers[carrier] ?? l10n.settingsPushOff,
        about: _aboutOf(_carriers[carrier]),
      ),
    );
    if (chosen != null) _carrier.value = chosen;
  }

  String _aboutOf(String? carrier) {
    final l10n = L10n.of(context);
    return carrier == null
        ? l10n.settingsPushNone
        : l10n.settingsPushAbout(carrier);
  }

  /// What the reader does not get, although they turned it on.
  String? _problemWith(String? carrier) {
    final l10n = L10n.of(context);
    final push = widget.row.push;
    if (push == null || carrier == null) return null;
    // There is nothing to open for our own part.
    if (push.needsReader && carrier != _google) {
      return l10n.settingsPushFinish(carrier);
    }
    final silent = push.silentServers;
    return silent.isEmpty || _stays.value
        ? null
        : l10n.settingsPushSilent(
            silent
                .map((server) => shownName(nameOfServer(_values, server)))
                .join(', '),
          );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_isOn, _carrier, _stays, widget.row.push]),
    builder: (context, _) {
      final l10n = L10n.of(context);
      final isAllowed = _isAllowed;
      final isOn = _isOn.value && (isAllowed ?? false);
      // The switch names whom it would choose.
      final carrier = !isOn && _carrier.value.isEmpty
          ? _carriers.values.firstOrNull
          : _carriers[_carrier.value];
      final canInstall =
          _carriers.isEmpty && PushRegistrations.platform != null;
      return Column(
        children: [
          if (isAllowed == null)
            ListTile(title: Text(widget.row.title))
          else
            SwitchListTile(
              title: Text(widget.row.title),
              subtitle: carrier == null && _stays.value
                  ? null
                  : Text(
                      canInstall ? l10n.settingsPushInstall : _aboutOf(carrier),
                    ),
              value: isOn,
              onChanged: (wanted) =>
                  wanted ? unawaited(_turnOn()) : _isOn.value = false,
            ),
          if (isOn && _carriers.isNotEmpty)
            ListTile(
              title: Text(l10n.settingsPushSource),
              subtitle: Text(
                [
                  carrier ?? l10n.settingsPushOff,
                  ?_problemWith(carrier),
                ].join('\n'),
              ),
              trailing: const Icon(Icons.expand_more_rounded),
              onTap: () => unawaited(_choose()),
            ),
        ],
      );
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
