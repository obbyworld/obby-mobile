import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/features/chat/server_notice.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_jump_buttons.dart';

/// What the server said to us alone.
class NoticesView extends StatefulWidget {
  const new({
    required this.notices,
    required this.onSeen,
    required this.onIrcLink,
    super.key,
  });

  final ValueListenable<List<ServerNotice>> notices;

  /// The reader has them in front of them.
  final VoidCallback onSeen;
  final ValueChanged<ServerLink> onIrcLink;

  @override
  State<NoticesView> createState() => _NoticesViewState();
}

class _NoticesViewState extends State<NoticesView> {
  final _reader = TimelineController();

  @override
  void initState() {
    super.initState();
    widget.notices.addListener(widget.onSeen);
    scheduleMicrotask(widget.onSeen);
  }

  @override
  void dispose() {
    widget.notices.removeListener(widget.onSeen);
    _reader.dispose();
    super.dispose();
  }

  Widget _buildRow(BuildContext context, ServerNotice notice) =>
      NoticeRow(notice, onIrcLink: widget.onIrcLink);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.notices,
    builder: (context, notices, _) => notices.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                L10n.of(context).chatNoNotices,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          )
        : Timeline<ServerNotice>(
            controller: _reader,
            items: notices,
            idOf: (notice) => notice.id,
            timeOf: (notice) => notice.time,
            itemBuilder: _buildRow,
            jumpButtons: TimelineJumpButtons(
              onLatest: () => unawaited(_reader.jumpToLatest()),
            ),
          ),
  );
}

class NoticeRow extends StatelessWidget {
  const new(this.notice, {required this.onIrcLink, super.key});

  static final _parser = MessageParser(
    linkLabel: ChatLink.labelOf,
    readsMarkdown: false,
    mostCharacters: ServerNotice.mostCharacters,
    mostLines: 400,
  );

  final ServerNotice notice;
  final ValueChanged<ServerLink> onIrcLink;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (notice.kind == .problem)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline_rounded,
              size: 18,
              applyTextScaling: true,
              color: ObbyColors.of(context).danger,
            ),
          ),
        Expanded(
          child: SelectionArea(
            child: notice.kind.isPreformatted
                ? _Preformatted(
                    time: _timeOf(context),
                    child: _buildText(context),
                  )
                : _buildText(context, tail: _timeOf(context, gap: '  ')),
          ),
        ),
      ],
    ),
  );

  TextSpan _timeOf(BuildContext context, {String gap = ''}) => TextSpan(
    text: '$gap${timeText(context, notice.time)}',
    style: Theme.of(context).textTheme.bodySmall,
  );

  Widget _buildText(BuildContext context, {InlineSpan? tail}) => MessageText(
    _parser.parse(notice.text),
    tail: tail,
    onLink: (address, shownText) =>
        openChatLink(context, onIrcLink, address, shownText),
  );
}

/// Lines that keep their width, because servers draw with them.
class _Preformatted extends StatelessWidget {
  const new({required this.child, required this.time});

  final Widget child;
  final InlineSpan time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Theme(
            data: theme.copyWith(
              textTheme: text.copyWith(bodyLarge: text.bodyMedium!.mono),
            ),
            child: IntrinsicWidth(child: child),
          ),
        ),
        Text.rich(time),
      ],
    );
  }
}
