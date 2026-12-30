import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

final _parser = MessageParser(
  linkLabel: ChatLink.labelOf,
  readsMarkdown: false,
);

/// Shows the whole topic of [channel]. Those who may change it can do so.
Future<void> showTopicSheet(
  BuildContext opener, {
  required Session session,
  required TargetSummary channel,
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
            ValueListenableBuilder(
              valueListenable: session.membersOf(channel.name),
              builder: (context, members, _) =>
                  _mayChangeTopic(session, channel, members)
                  ? TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        if (opener.mounted) {
                          unawaited(_changeTopic(opener, session, channel));
                        }
                      },
                      icon: const Icon(Icons.edit_rounded),
                      label: Text(l10n.chatChangeTopic),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    },
  ),
);

/// A voice (`+`) gives no right to change a protected topic, and every rank
/// above it does.
bool _mayChangeTopic(
  Session session,
  TargetSummary channel,
  List<Member> members,
) {
  final ClientState(:me, :phase) = session.state.value;
  if (phase != .registered) return false;
  final own = members
      .where((it) => session.fold(it.person.nick) == session.fold(me.nick))
      .firstOrNull;
  return own != null &&
      (!channel.modes.containsKey('t') ||
          own.prefixes.replaceAll('+', '').isNotEmpty);
}

Future<void> _changeTopic(
  BuildContext context,
  Session session,
  TargetSummary channel,
) async {
  final topic = await showDialog<String>(
    context: context,
    builder: (context) => _TopicDialog(
      channel.topic ?? '',
      longest: int.tryParse(session.state.value.isupport['TOPICLEN'] ?? ''),
    ),
  );
  if (topic == null || topic == channel.topic) return;
  session.send(CommandSetTopic(channel: channel.name, topic: topic));
}

class _TopicDialog extends StatefulWidget {
  const new(this.topic, {required this.longest});

  final String topic;
  final int? longest;

  @override
  State<_TopicDialog> createState() => _TopicDialogState();
}

class _TopicDialogState extends State<_TopicDialog> {
  late final _text = TextEditingController(text: widget.topic);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    void save() => Navigator.pop(context, _text.text.trim());
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.chatChangeTopic),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: _text,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          maxLength: widget.longest,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => save(),
          inputFormatters: [
            FilteringTextInputFormatter.deny(
              RegExp(r'[\r\n]+'),
              replacementString: ' ',
            ),
          ],
          decoration: InputDecoration(fillColor: ObbyColors.of(context).pane),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: save, child: Text(l10n.channelsSave)),
      ],
    );
  }
}
