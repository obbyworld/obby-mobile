import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';

final _parser = MessageParser(
  linkLabel: ChatLink.labelOf,
  readsMarkdown: false,
);

/// Shows the whole topic of [channel], and the way to its settings.
Future<void> showTopicSheet(
  BuildContext opener, {
  required TargetSummary channel,
  required VoidCallback onSettings,
  required ValueChanged<ServerLink> onIrcLink,
}) => showObbySheet(
  opener,
  title: shownName(channel.name),
  child: Builder(
    builder: (context) {
      final l10n = L10n.of(context);
      final small = Theme.of(context).textTheme.bodySmall;
      final TargetSummary(:topic, :topicBy, :topicAtMs) = channel;
      final hasTopic = topic != null && topic.isNotEmpty;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (hasTopic)
              SelectionArea(
                child: MessageText(
                  _parser.parseWhole(topic),
                  onLink: (address, shownText) =>
                      openChatLink(context, onIrcLink, address, shownText),
                ),
              )
            else
              Text(l10n.chatNoTopic, style: small),
            if (topicBy != null && topicAtMs != null && hasTopic)
              Text(
                l10n.chatTopicSetBy(
                  '\u2068${shownName(topicBy.split('!').first)}\u2069',
                  fullTimeText(
                    context,
                    DateTime.fromMillisecondsSinceEpoch(topicAtMs),
                  ),
                ),
                style: small,
              ),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onSettings();
              },
              icon: const Icon(Icons.tune_rounded),
              label: Text(l10n.channelSettings),
            ),
          ],
        ),
      );
    },
  ),
);
