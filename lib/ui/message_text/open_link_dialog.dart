import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

typedef LinkFacts = ({
  String host,
  String address,
  String? shownAs,
  bool hasLogin,
  bool isLookalike,
  bool isPlaintext,
});

/// Shows where a link really goes. True when the reader wants to open it.
///
/// With [onLoad] the reader can have the picture there in the chat.
Future<bool> askToOpenLink(
  BuildContext context,
  LinkFacts link, {
  VoidCallback? onLoad,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => OpenLinkDialog(link, onLoad: onLoad),
    ) ??
    false;

class OpenLinkDialog extends StatelessWidget {
  const new(this.link, {this.onLoad, super.key});

  final LinkFacts link;
  final VoidCallback? onLoad;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 480),
      title: Text(l10n.linkOpenTitle, style: text.titleMedium),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            link.host,
            textDirection: TextDirection.ltr,
            style: text.titleLarge!.mono,
          ),
          for (final warning in [
            if (link.shownAs case final shownAs?) l10n.linkShownAs(shownAs),
            if (link.isLookalike) l10n.linkLookalike,
            if (link.hasLogin) l10n.linkHasLogin,
            if (link.isPlaintext) l10n.linkNotEncrypted,
          ])
            _Warning(warning),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.pane,
              borderRadius: BorderRadius.circular(ObbyRadius.control),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      link.address,
                      textDirection: TextDirection.ltr,
                      style: text.bodySmall!.mono,
                    ),
                  ),
                ),
                CopyButton(link.address),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        if (onLoad case final onLoad?)
          TextButton(
            onPressed: () {
              Navigator.pop(context, false);
              onLoad();
            },
            child: Text(l10n.linkLoad),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.linkOpen),
        ),
      ],
    );
  }
}

class _Warning extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final color = ObbyColors.of(context).danger;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Icon(
          Icons.warning_amber_rounded,
          size: 20,
          color: color,
          applyTextScaling: true,
        ),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium!
                .copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
