import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/features/chat/search/search_text.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';

/// One message that was found, with the words in bold.
class SearchResult extends StatelessWidget {
  const new(
    this.message, {
    required this.search,
    required this.parser,
    required this.place,
    required this.person,
    required this.fold,
    required this.avatars,
    required this.onTap,
    super.key,
  });

  static const _avatarSize = 36.0;

  /// How much of the text may stand before the first word that was found.
  static const _mostBefore = 40;

  final ChatMessage message;
  final HistorySearch search;
  final MessageParser parser;

  /// The names of the chat and the server, as far as they tell something.
  final List<String> place;
  final ValueListenable<Person?> person;
  final CaseFolded Function(String nick) fold;
  final AvatarBuilder avatars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final time = timeOf(message);
    final when = DateUtils.isSameDay(time, DateTime.now())
        ? timeText(context, time)
        : MaterialLocalizations.of(context).formatShortDate(time);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: ValueListenableBuilder(
          valueListenable: person,
          builder: (context, person, _) {
            final author = MessageAuthor(message, person, fold: fold);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                if (showsPictures(context))
                  CirclePicture(
                    builder: avatars,
                    metadata: author.metadata,
                    fallback: IdentityCircle(
                      id: author.id,
                      name: author.name,
                      size: _avatarSize,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: OneLine(
                              author.name,
                              style: author.styleOf(context),
                            ),
                          ),
                          Text(when, style: text.bodySmall),
                        ],
                      ),
                      if (place.isNotEmpty)
                        OneLine(place.join(' · '), style: text.bodySmall),
                      const SizedBox(height: 2),
                      Text.rich(
                        _textOf(text.bodyMedium!),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  TextSpan _textOf(TextStyle style) {
    final whole = parser.parse(message.text).oneLine;
    final first = matchesIn(whole, search).firstOrNull?.start ?? 0;
    final from = first <= _mostBefore
        ? 0
        : whole.indexOf(' ', first - _mostBefore) + 1;
    final shown = whole.substring(min(from, first));
    final bold = style.copyWith(fontWeight: FontWeight.w700);
    final spans = <TextSpan>[];
    var done = 0;
    for (final match in matchesIn(shown, search)) {
      spans
        ..add(TextSpan(text: shown.substring(done, match.start)))
        ..add(TextSpan(text: match[0], style: bold));
      done = match.end;
    }
    return TextSpan(
      style: style,
      children: [
        if (from > 0) const TextSpan(text: '… '),
        ...spans,
        TextSpan(text: shown.substring(done)),
      ],
    );
  }
}
