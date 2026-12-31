import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/channels/channel_directory.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Lets the server leave channels out of its list, which saves a slow
/// connection the whole of it.
class ChannelFilterForm extends StatefulWidget {
  const new({
    required this.offered,
    required this.filters,
    required this.onApply,
    super.key,
  });

  final List<ChannelFilter> offered;
  final Map<ChannelFilter, String> filters;
  final ValueChanged<Map<ChannelFilter, String>> onApply;

  @override
  State<ChannelFilterForm> createState() => _ChannelFilterFormState();
}

class _ChannelFilterFormState extends State<ChannelFilterForm> {
  late final Map<ChannelFilter, TextEditingController> _values = {
    for (final filter in widget.offered)
      filter: TextEditingController(text: widget.filters[filter]),
  };

  @override
  void dispose() {
    for (final value in _values.values) {
      value.dispose();
    }
    super.dispose();
  }

  void _apply() => widget.onApply({
    for (final MapEntry(key: filter, value: field) in _values.entries)
      if (field.text.isNotEmpty) filter: field.text,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final MapEntry(key: filter, value: field) in _values.entries)
            TextField(
              controller: field,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: filter.isMask
                  ? TextInputType.text
                  : TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                if (filter.isMask)
                  FilteringTextInputFormatter.deny(
                    RegExp(r'[\s,\x00-\x1f\x7f]'),
                  )
                else ...[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
              ],
              decoration: InputDecoration(
                labelText: _labelOf(l10n, filter),
                fillColor: ObbyColors.of(context).pane,
              ),
            ),
          FilledButton(
            onPressed: _apply,
            child: Text(l10n.browseApply, textAlign: .center),
          ),
        ],
      ),
    );
  }
}

String _labelOf(L10n l10n, ChannelFilter filter) => switch (filter) {
  .minUsers => l10n.browseMinUsers,
  .maxUsers => l10n.browseMaxUsers,
  .createdAfter => l10n.browseCreatedAfter,
  .createdBefore => l10n.browseCreatedBefore,
  .topicAfter => l10n.browseTopicAfter,
  .topicBefore => l10n.browseTopicBefore,
  .mask => l10n.browseMask,
  .notMask => l10n.browseNotMask,
};
