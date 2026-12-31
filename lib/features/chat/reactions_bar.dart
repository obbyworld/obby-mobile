import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/message_actions.dart';
import 'package:obby_mobile/features/chat/message_gestures.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _mostShown = 20;
const _longestReaction = 12;

/// Every reaction to a message, with how many people chose it. A tap adds ours
/// or takes it back, and holding one tells who they are.
class ReactionsBar extends StatelessWidget {
  const new(this.message, this.scope, {super.key});

  final ChatMessage message;
  final ChatScope scope;

  bool _isShown(String nick) =>
      scope.fold(nick) == scope.fold(scope.me) || !scope.ignores(nick);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: scope.hostsOf(message.reactions.values.flattened.toSet()),
    builder: (context, _) => _buildBar(),
  );

  Widget _buildBar() {
    final mine = scope.reactionsOfMine(message);
    final shown = {
      for (final MapEntry(key: emoji, value: nicks)
          in message.reactions.entries)
        if (nicks.where(_isShown).toList() case final nicks
            when nicks.isNotEmpty)
          emoji: nicks,
    };
    return Wrap(
      spacing: 6,
      children: [
        for (final MapEntry(key: emoji, value: nicks) in shown.entries.take(
          _mostShown,
        ))
          _Reaction(
            emoji,
            nicks,
            isMine: mine.contains(emoji),
            onTap:
                scope.canReact(message) &&
                    (scope.can.unreact || !mine.contains(emoji))
                ? () => scope.toggleReaction(message, emoji)
                : null,
          ),
      ],
    );
  }
}

class _Reaction extends StatelessWidget {
  const new(
    this.emoji,
    this.nicks, {
    required this.isMine,
    required this.onTap,
  });

  final String emoji;
  final List<String> nicks;
  final bool isMine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final shown = shownName(emoji).characters.take(_longestReaction).toString();
    final names = nicks.take(_mostShown).map(shownName).join(', ');
    return Tooltip(
      message: nicks.length > _mostShown
          ? l10n.chatNamesAndMore(nicks.length - _mostShown, names)
          : names,
      triggerMode: TooltipTriggerMode.manual,
      child: Builder(
        builder: (context) => RawGestureDetector(
          excludeFromSemantics: true,
          gestures: holding(
            () => context
                .findAncestorStateOfType<TooltipState>()!
                .ensureTooltipVisible(),
          ),
          child: Semantics(
            button: true,
            selected: isMine,
            label: isMine
                ? l10n.chatRemoveReaction(shown)
                : l10n.chatAddReactionOf(shown),
            child: InkWell(
              onTap: onTap,
              customBorder: const StadiumBorder(),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: kMinInteractiveDimension,
                  minHeight: kMinInteractiveDimension,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      color: isMine
                          ? colors.accent.withValues(alpha: 0.3)
                          : colors.pane,
                    ),
                    child: Text(
                      '$shown ${nicks.length}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
