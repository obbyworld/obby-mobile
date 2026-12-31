import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';

/// The system keeps the language of each app, so this only leads there.
class LanguageRow extends SettingRow {
  const new(super.group, super.title, {super.about, super.words});

  static const channel = MethodChannel('world.obby.mobile/language');

  /// Whether the system has no page for this, which only a tap can tell.
  static final ValueNotifier<bool> isMissing = ValueNotifier(false);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: isMissing,
    builder: (_, isMissing, _) => isMissing
        ? const SizedBox.shrink()
        : ListTile(
            title: Text(title),
            subtitle: subtitle,
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () => unawaited(_choose()),
          ),
  );

  static Future<void> _choose() async {
    try {
      await channel.invokeMethod<void>('choose');
    } on PlatformException {
      isMissing.value = true;
    } on MissingPluginException {
      isMissing.value = true;
    }
  }
}
