import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/settings/setting_group.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// One row of the settings. The search looks through its [searchText].
abstract class SettingRow extends StatelessWidget {
  // The search finds a row by its title, and nothing else needs a key.
  // ignore: use_key_in_widget_constructors
  const new(this.group, this.title, {this.about = '', this.words = ''});

  final SettingGroup group;
  final String title;
  final String about;

  /// More words that people call it by.
  final String words;

  String get searchText => '$title $about $words';

  Widget? get subtitle => about.isEmpty ? null : Text(about);
}

class ToggleRow extends SettingRow {
  const new(
    super.group,
    this.setting,
    super.title, {
    super.about,
    super.words,
    this.needs,
  });

  final Setting<bool> setting;

  /// This one has no effect while that one is off.
  final Setting<bool>? needs;

  @override
  Widget build(BuildContext context) => _ValueBuilder(
    setting,
    needs: needs,
    builder: (value, isEnabled) => SwitchListTile(
      title: Text(title),
      subtitle: subtitle,
      value: value.value,
      onChanged: isEnabled ? (isOn) => value.value = isOn : null,
    ),
  );
}

class _ValueBuilder<T extends Object> extends StatelessWidget {
  const new(this.setting, {required this.needs, required this.builder});

  final Setting<T> setting;
  final Setting<bool>? needs;
  final Widget Function(ValueNotifier<T> value, bool isEnabled) builder;

  @override
  Widget build(BuildContext context) {
    final values = context.read<ValueStore>();
    final value = values.of(setting);
    final needed = switch (needs) {
      final needs? => values.of(needs),
      null => null,
    };
    return ListenableBuilder(
      listenable: Listenable.merge([value, needed]),
      builder: (_, _) => builder(value, needed?.value ?? true),
    );
  }
}

typedef Choice = ({String name, String about});

class ChoiceRow<T extends Object> extends SettingRow {
  const new(
    super.group,
    this.setting,
    super.title, {
    required this.describe,
    this.confirm,
    super.about,
    super.words,
    this.needs,
  });

  final Setting<T> setting;
  final Setting<bool>? needs;
  final Choice Function(T option) describe;

  /// Asks before an option that deletes something.
  final Future<bool> Function(BuildContext context, T option)? confirm;

  @override
  String get searchText => [
    super.searchText,
    for (final option in setting.options!)
      if (describe(option) case (:final name, :final about)) '$name $about',
  ].join(' ');

  @override
  Widget build(BuildContext context) => _ValueBuilder(
    setting,
    needs: needs,
    builder: (value, isEnabled) => ListTile(
      title: Text(title),
      subtitle: Text(describe(value.value).name),
      trailing: const Icon(Icons.expand_more_rounded),
      enabled: isEnabled,
      onTap: () => unawaited(_choose(context, value)),
    ),
  );

  Future<void> _choose(BuildContext context, ValueNotifier<T> value) async {
    // This row can be gone when the reader answers.
    final lasting = Navigator.of(context, rootNavigator: true).context;
    final chosen = await chooseOne(
      context,
      title: title,
      about: about,
      options: setting.options!,
      current: value.value,
      describe: describe,
    );
    if (chosen == null || !lasting.mounted) return;
    if (await confirm?.call(lasting, chosen) ?? true) value.value = chosen;
  }
}

Future<T?> chooseOne<T extends Object>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T? current,
  required Choice Function(T option) describe,
  String about = '',
}) => showObbySheet<T>(
  context,
  title: title,
  child: Builder(
    builder: (context) => RadioGroup<T>(
      groupValue: current,
      onChanged: (option) => Navigator.pop(context, option),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (about.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(about, style: Theme.of(context).textTheme.bodySmall),
            ),
          for (final option in options)
            if (describe(option) case (:final name, :final about))
              RadioListTile(
                value: option,
                title: Text(name),
                subtitle: about.isEmpty ? null : Text(about),
              ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  ),
);

class TextRow extends SettingRow {
  const new(super.group, this.setting, super.title, {super.about, super.words});

  final Setting<String> setting;

  /// About what fits into a line of IRC.
  static const _mostLength = 300;

  @override
  Widget build(BuildContext context) {
    final value = context.read<ValueStore>().of(setting);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: TextFormField(
        initialValue: value.value,
        maxLength: _mostLength,
        buildCounter: (
          _, {
          required currentLength,
          required isFocused,
          maxLength,
        }) => null,
        onChanged: (text) => value.value = text.trim(),
        decoration: InputDecoration(
          labelText: title,
          border: labeledFieldBorder,
          helperText: about,
          helperMaxLines: 5,
        ),
      ),
    );
  }
}
