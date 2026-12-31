import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/avatar/person_name.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// What a person says of themselves, on one line and without its codes.
String shownStatus(String text) =>
    removeHidden(RawText(text, mostCharacters: 160, mostLines: 1).text).trim();

/// One person in the list of a channel. Their nick is always there, so nobody
/// can pose as another one.
class MemberRow extends StatelessWidget {
  const new(
    this.person, {
    required this.id,
    required this.pictures,
    required this.onTap,
    required this.onMore,
    super.key,
  });

  final Person person;

  /// The folded nick.
  final String id;
  final AvatarBuilder pictures;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final surface = ObbyColors.of(context).pane;
    final nick = shownName(person.nick);
    final name = displayNameIn(person.metadata) ?? nick;
    final isAway = person.away != null;
    final detail = [
      if (name != nick) nick,
      shownStatus(
        person.away ?? person.metadata['status'] ?? person.realname ?? '',
      ),
    ].where((part) => part.isNotEmpty && part != name).join(' · ');
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        onSecondaryTap: onMore,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 12,
            children: [
              if (showsPictures(context))
                ExcludeSemantics(
                  child: PresenceAvatar(
                    id: id,
                    name: name,
                    presence: isAway ? .away : .online,
                    surface: surface,
                    picture: (fallback) => CirclePicture(
                      builder: pictures,
                      metadata: person.metadata,
                      fallback: fallback,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: OneLine(
                            name,
                            style: nameStyleOf(
                              context,
                              id: id,
                              chose: person.metadata['color'],
                              surface: surface,
                            ),
                          ),
                        ),
                        PersonBadges(
                          isBot: person.bot,
                          isOperator: person.operator,
                        ),
                      ],
                    ),
                    if (detail.isNotEmpty)
                      OneLine(
                        detail,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    Semantics(
                      button: true,
                      label: isAway ? l10n.channelsAway : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
