import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/invite_sheet.dart';
import 'package:obby_mobile/features/members/member_groups.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/panes/side_bar.dart';
import 'package:obby_mobile/ui/row_height.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Everyone in a channel by rank.
class MemberList extends StatefulWidget {
  const new({
    required this.session,
    required this.channel,
    required this.pictures,
    required this.onClose,
    required this.onPerson,
    required this.onMore,
    required this.address,
    super.key,
  });

  final Session session;
  final String channel;
  final AvatarBuilder pictures;
  final VoidCallback onClose;
  final ValueChanged<String> onPerson;

  /// Lists what can be done with somebody.
  final ValueChanged<String> onMore;

  /// Where others can reach the channel, or null.
  final ValueGetter<ServerLink?> address;

  @override
  State<MemberList> createState() => _MemberListState();
}

class _MemberListState extends State<MemberList> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  late final ValueListenable<List<Member>> _members = widget.session.membersOf(
    widget.channel,
  );

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildField(context),
        Expanded(
          child: ListenableBuilder(
            // The engine only reads the members while somebody listens, and the
            // pane of a phone is mostly off screen.
            listenable: Listenable.merge([
              if (TickerMode.valuesOf(context).enabled) _members,
              _query,
            ]),
            builder: (context, _) => _buildMembers(context),
          ),
        ),
      ],
    ),
  );

  Widget _buildField(BuildContext context) {
    final l10n = L10n.of(context);
    return SideBar(
      onClose: widget.onClose,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _query,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.membersSearch,
                suffixIcon: ListenableBuilder(
                  listenable: _query,
                  builder: (context, _) => _query.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: l10n.membersClearSearch,
                          onPressed: _query.clear,
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
          ),
          InviteButton(widget.session, widget.channel, address: widget.address),
        ],
      ),
    );
  }

  Widget _buildMembers(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final members = _members.value;
    final groups = groupsOf(
      members,
      prefixes: widget.session.state.value.isupport['PREFIX'],
      query: _query.text,
    );
    if (groups.isEmpty) {
      return members.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Semantics(
                liveRegion: true,
                child: Text(l10n.membersNoMatch, style: text.bodySmall),
              ),
            );
    }
    final rowHeight = rowHeightOf(context, [text.titleMedium, text.bodySmall]);
    return Scrollbar(
      controller: _scroll,
      interactive: true,
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          for (final (:rank, :members) in groups)
            SliverMainAxisGroup(
              slivers: [
                PinnedHeaderSliver(
                  child: _RankHeader(rankName(rank, l10n), members.length),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: rowHeight,
                  itemCount: members.length,
                  itemBuilder: (context, index) => _buildRow(members[index]),
                ),
              ],
            ),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(Member member) {
    final nick = member.person.nick;
    return MemberRow(
      member.person,
      id: widget.session.fold(nick),
      pictures: widget.pictures,
      onTap: () => widget.onPerson(nick),
      onMore: () => widget.onMore(nick),
    );
  }
}

class _RankHeader extends StatelessWidget {
  const new(this.name, this.count);

  final String name;
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: ColoredBox(
      color: ObbyColors.of(context).pane,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          '$name  $count',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
    ),
  );
}
