import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';

/// The system keeps the language of each app, so this only leads there.
class LanguageRow extends SettingRow {
  const new(super.group, super.title, {super.about, super.words});

  static const channel = MethodChannel('world.obby.mobile/language');

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: subtitle,
    trailing: const Icon(Icons.open_in_new_rounded),
    onTap: () => unawaited(channel.invokeMethod<void>('choose')),
  );
}
