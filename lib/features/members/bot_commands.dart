import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/features/members/whois_facts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// What a bot can be asked to do, in its own words.
class BotCommands extends StatelessWidget {
  const new(this.commands, {required this.runnerOf, super.key});

  final List<BotCommand> commands;

  /// Writes a command for the reader to send, or null where it does not run.
  final VoidCallback? Function(BotCommand command) runnerOf;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FactsTitle(L10n.of(context).botsCommands),
        ),
        for (final command in commands) _buildCommand(context, command),
      ],
    );
  }

  Widget _buildCommand(BuildContext context, BotCommand command) {
    final l10n = L10n.of(context);
    final onRun = runnerOf(command);
    final BotCommand(:name, :description, :options) = command;
    final about = shownStatus(description ?? '');
    return ListTile(
      onTap: onRun,
      title: Text(
        [
          '/${shownName(name)}',
          for (final option in options)
            if (option.required)
              '<${shownName(option.name)}>'
            else
              '[${shownName(option.name)}]',
        ].join(' '),
        textDirection: TextDirection.ltr,
        textAlign: technicalAlign(context),
        style: Theme.of(context).textTheme.bodyLarge!.mono.copyWith(
          color: onRun == null ? ObbyColors.of(context).muted : null,
        ),
      ),
      subtitle: about.isEmpty && onRun != null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (about.isNotEmpty)
                  Text(
                    about,
                    textDirection: directionOfText(about),
                    textAlign: sideOf(context),
                  ),
                if (onRun == null) Text(l10n.botsOpenChannel),
              ],
            ),
    );
  }
}
