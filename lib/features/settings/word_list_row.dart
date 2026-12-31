import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/settings/setting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

/// A list that the reader adds to and removes from.
class WordListRow extends SettingRow {
  const new(
    super.group,
    this.setting,
    super.title, {
    required this.typed,
    super.about,
    super.words,
    this.read = _trimmed,
    this.invalid = '',
  });

  final Setting<List<String>> setting;

  /// What is not added yet.
  final TextEditingController typed;

  /// What the reader means with the text, or null when it makes no sense, and
  /// then we show [invalid].
  final String? Function(String typed) read;
  final String invalid;

  static String _trimmed(String typed) => typed.trim();

  @override
  Widget build(BuildContext context) => _WordList(this);
}

class _WordList extends StatefulWidget {
  const new(this.row);

  final WordListRow row;

  @override
  State<_WordList> createState() => _WordListState();
}

class _WordListState extends State<_WordList> {
  final _focus = FocusNode();
  late final ValueNotifier<List<String>> _list = context.read<ValueStore>().of(
    widget.row.setting,
  );
  String? _error;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final typed = widget.row.typed;
    if (typed.text.trim().isEmpty) return;
    final word = widget.row.read(typed.text);
    final isKnown = _list.value.any(
      (known) => known.toLowerCase() == word?.toLowerCase(),
    );
    setState(
      () => _error = word == null
          ? widget.row.invalid
          : isKnown
          ? L10n.of(context).settingsListed
          : null,
    );
    if (_error == null) {
      _list.value = [..._list.value, word!];
      typed.clear();
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            controller: widget.row.typed,
            focusNode: _focus,
            autocorrect: false,
            maxLength: 200,
            buildCounter: (
              _, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => null,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              labelText: widget.row.title,
              border: labeledFieldBorder,
              helperText: widget.row.about,
              helperMaxLines: 10,
              errorText: _error,
              errorMaxLines: 5,
              suffixIcon: IconButton(
                tooltip: l10n.settingsAdd,
                icon: const Icon(Icons.add_rounded),
                onPressed: _add,
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _list,
          builder: (context, list, _) => Column(
            children: [
              for (final word in list)
                ListTile(
                  title: Text(
                    '\u2068$word\u2069',
                    style: Theme.of(context).textTheme.bodyLarge!.mono,
                  ),
                  trailing: IconButton(
                    tooltip: l10n.settingsRemove,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _list.value = [
                      for (final other in list)
                        if (other != word) other,
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
