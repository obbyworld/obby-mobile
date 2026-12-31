import 'dart:convert';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// What a channel says about itself. The name comes last, since the others are
/// changed under the one it has.
enum ChannelFact {
  topic(null),
  displayName('display-name'),
  avatar('avatar'),
  emoji('draft/emoji'),
  name(null);

  new(this.key);

  /// Its key in the metadata, or null when it has a command of its own.
  final String? key;

  bool isOfferedIn(ClientState state) => switch (this) {
    topic => true,
    displayName || avatar || emoji => _has(state, 'draft/metadata-2') != null,
    name => _has(state, 'draft/channel-rename') != null,
  };

  String textIn(TargetSummary channel) => switch (this) {
    topic => channel.topic ?? '',
    displayName || avatar || emoji => channel.channelMetadata[key] ?? '',
    name => channel.name,
  };

  /// What is wrong with [text], or null.
  String? problemOf(String text, ClientState state, L10n l10n) {
    final longest = switch (this) {
      topic => int.tryParse(state.isupport['TOPICLEN'] ?? ''),
      name => int.tryParse(state.isupport['CHANNELLEN'] ?? ''),
      displayName || avatar || emoji => int.tryParse(
        RegExp(r'(?:^|,)max-value-bytes=(\d+)')
                .firstMatch(_has(state, 'draft/metadata-2')?.value ?? '')?[1] ??
            '',
      ),
    };
    if (longest != null && utf8.encode(text).length > longest) {
      return l10n.profileTooLong;
    }
    return switch (this) {
      topic || displayName => null,
      avatar || emoji =>
        text.isEmpty || ChatLink.parse(text) is WebLink
            ? null
            : l10n.profileBadAddress,
      name => text.isEmpty ? l10n.profileRequired : null,
    };
  }

  /// Changes it to [text]. Only a new name has a [reason].
  Future<Answer> change(
    Session session,
    String channel,
    String text, {
    String reason = '',
  }) {
    bool isHere(String name) => session.fold(name) == session.fold(channel);
    return session.ask(
      switch (this) {
        topic => CommandSetTopic(channel: channel, topic: text),
        displayName || avatar || emoji => CommandSetMetadata(
          target: channel,
          key: key!,
          value: text.isEmpty ? null : text,
        ),
        name => CommandRenameChannel(
          channel: channel,
          newName: text,
          reason: reason.isEmpty ? null : reason,
        ),
      },
      isDone: (event) => switch (event) {
        ObbyEventModelChanged(:final change) => switch (change) {
          ModelChangeChannelTopicChanged(channel: final name) =>
            this == topic && isHere(name),
          ModelChangeMetadataChanged(:final target, key: final changed) =>
            key != null && changed == key && isHere(target),
          ModelChangeChannelRenamed(:final from) =>
            this == name && isHere(from),
          _ => false,
        },
        _ => false,
      },
      about: [
        channel,
        switch (this) {
          topic => 'TOPIC',
          displayName || avatar || emoji => 'METADATA',
          name => 'RENAME',
        },
      ],
    );
  }
}

Capability? _has(ClientState state, String name) =>
    state.caps.where((cap) => cap.name == name).firstOrNull;
