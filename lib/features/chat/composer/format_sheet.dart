import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/composer/styled_text.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/irc_palette.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

/// Changes how the selected part of [text] looks.
Future<void> formatSelection(BuildContext context, StyledText text) =>
    showObbyListSheet(
      context,
      title: L10n.of(context).composerFormat,
      builder: (context, scroll) => ListenableBuilder(
        listenable: text,
        builder: (context, _) => _FormatSheet(text, scroll),
      ),
    );

class _FormatSheet extends StatelessWidget {
  const new(this.text, this.scroll);

  final StyledText text;
  final ScrollController scroll;

  static const _swatch = 28.0;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: scroll,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: Text.rich(
            text.selectedSpan(context, Theme.of(context).textTheme.bodyLarge!),
            maxLines: 2,
            overflow: .ellipsis,
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        sliver: SliverToBoxAdapter(
          child: Wrap(
            children: [
              for (final format in TextFormat.values)
                IconButton(
                  tooltip: _nameOf(format, L10n.of(context)),
                  isSelected: text.isOn(format),
                  icon: Icon(_iconOf(format)),
                  onPressed: () => text.toggle(format),
                ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 56,
            mainAxisExtent: kMinInteractiveDimension,
          ),
          itemCount: ircPalette.length + 1,
          itemBuilder: (context, index) => index == 0
              ? _buildColor(context, null, L10n.of(context).composerNoColor)
              : _buildColor(
                  context,
                  Color(0xff000000 | ircPalette[index - 1]),
                  L10n.of(context).composerColorNumber('${index - 1}'),
                ),
        ),
      ),
    ],
  );

  Widget _buildColor(BuildContext context, Color? color, String name) {
    final colors = ObbyColors.of(context);
    final isOn = text.ink == color;
    final icon = color == null
        ? Icons.format_color_reset_rounded
        : isOn
        ? Icons.check_rounded
        : null;
    return IconButton(
      tooltip: name,
      isSelected: isOn,
      onPressed: () => text.ink = color,
      icon: Container(
        width: _swatch,
        height: _swatch,
        decoration: BoxDecoration(
          color: color,
          shape: .circle,
          border: Border.all(color: isOn ? colors.accent : colors.muted),
        ),
        child: icon == null
            ? null
            : Icon(
                icon,
                size: 18,
                color: color == null
                    ? colors.muted
                    : contrastOf(color, Colors.white) >
                          contrastOf(color, Colors.black)
                    ? Colors.white
                    : Colors.black,
              ),
      ),
    );
  }

  static String _nameOf(TextFormat format, L10n texts) => switch (format) {
    .bold => texts.composerBold,
    .italic => texts.composerItalic,
    .underline => texts.composerUnderline,
    .strikethrough => texts.composerStrikethrough,
    .monospace => texts.composerMonospace,
  };

  static IconData _iconOf(TextFormat format) => switch (format) {
    .bold => Icons.format_bold_rounded,
    .italic => Icons.format_italic_rounded,
    .underline => Icons.format_underlined_rounded,
    .strikethrough => Icons.strikethrough_s_rounded,
    .monospace => Icons.code_rounded,
  };
}
