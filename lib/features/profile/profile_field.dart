import 'dart:convert';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

/// What the reader can say about themselves on a server. The nick comes last,
/// since the answers to the others name us by the one we have.
enum ProfileField {
  displayName('display-name'),
  avatar('avatar'),
  color('color'),
  status('status'),
  pronouns('pronouns'),
  homepage('homepage'),
  realName(null),
  bot(null),
  nick(null);

  new(this.key);

  /// Its key in the metadata, or null when it has a command of its own.
  final String? key;

  bool isOfferedIn(ClientState state) => switch (this) {
    nick || realName => true,
    // The engine does not follow a mode of ours that has a name.
    bot => _botModeIn(state) != null && !_has(state, 'draft/named-modes'),
    displayName ||
    avatar ||
    color ||
    status ||
    pronouns ||
    homepage => metadataIn(state) != null,
  };

  /// What the server knows now. A text is empty without a value.
  String valueIn(Session session) {
    final state = session.state.value;
    return switch (this) {
      nick => state.me.nick,
      realName => session.personOf(state.me.nick).value?.realname ?? '',
      bot => state.me.modes.contains(_botModeIn(state) ?? ' ') ? 'on' : '',
      displayName ||
      avatar ||
      color ||
      status ||
      pronouns ||
      homepage => state.me.metadata[key] ?? '',
    };
  }

  /// Sets it to [value], or null when the server takes it only from the next
  /// connection.
  Command? commandFor(String value, ClientState state) => switch (this) {
    nick => CommandSetNick(nick: value),
    realName => canRename(state) ? CommandSetRealname(realname: value) : null,
    bot => CommandSetMode(
      target: state.me.nick,
      modes: '${value.isEmpty ? '-' : '+'}${_botModeIn(state)}',
      args: const [],
    ),
    displayName || avatar || color || status || pronouns || homepage =>
      CommandSetMetadata(key: key!, value: value.isEmpty ? null : value),
  };

  /// What is wrong with [value], or null.
  String? problemOf(String value, ClientState state, L10n l10n) {
    final longest = switch (this) {
      nick => _numberIn(state, 'NICKLEN'),
      realName => _numberIn(state, 'NAMELEN'),
      displayName ||
      avatar ||
      color ||
      status ||
      pronouns ||
      homepage => _longestValueIn(state),
      bot => null,
    };
    if (longest != null && utf8.encode(value).length > longest) {
      return l10n.profileTooLong;
    }
    return switch (this) {
      nick || realName => value.isEmpty ? l10n.profileRequired : null,
      avatar || homepage =>
        value.isEmpty || ChatLink.parse(value) is WebLink
            ? null
            : l10n.profileBadAddress,
      color =>
        value.isEmpty || chosenColor(value) != null
            ? null
            : l10n.profileBadColor,
      displayName || status || pronouns || bot => null,
    };
  }

  /// What [event] says about our change, or null when it is about something
  /// else. The change worked when there is no `refusal` in it.
  ({String? refusal})? answerIn(
    ObbyEvent event,
    String value,
    Session session,
    L10n l10n,
  ) {
    final state = session.state.value;
    final me = session.fold(state.me.nick);
    bool isUs(String nick) => session.fold(nick) == me;
    return switch (event) {
      ObbyEventModelChanged(:final change) => switch (change) {
        ModelChangeNickChanged(:final from) when this == nick && isUs(from) =>
          _done,
        ModelChangePersonChanged(:final person)
            // A server can cut it. Any other change about us comes here too.
            when this == realName &&
                isUs(person.nick) &&
                value.startsWith(person.realname ?? ' ') =>
          _done,
        ModelChangeMetadataChanged(:final target, key: final changed)
            when changed == key && isUs(target) =>
          _done,
        _ => null,
      },
      ObbyEventRawLine(message: RawMessage(:final command, :final params)) =>
        this == bot &&
                command == 'MODE' &&
                isUs(params.first) &&
                params.last.contains(_botModeIn(state)!)
            ? _done
            : _errors.contains(command)
            ? (refusal: l10n.accountRefused(shownName(params.last)))
            : null,
      ObbyEventServerReply(
        severity: Severity.fail,
        :final command,
        :final code,
        :final text,
      )
          when _commands.contains(command) =>
        code == 'KEY_NOT_SET'
            ? _done
            : (refusal: l10n.accountRefused(shownName(text))),
      ObbyEventCommandRefused(:final command, :final reason)
          when _commands.contains(command) =>
        (
          refusal: switch (reason) {
            RefusalNotOffered() => l10n.accountNotOffered,
            RefusalDisconnected() => l10n.channelsNotConnected,
            RefusalInsecureLink() => l10n.accountNotEncrypted,
            RefusalTooLong() => l10n.profileTooLong,
            RefusalInvalid() ||
            RefusalUnknownBotCommand() ||
            RefusalBotOption() ||
            RefusalKeysUnavailable() => l10n.accountInvalid,
          },
        ),
      _ => null,
    };
  }

  static const ({String? refusal}) _done = (refusal: null);

  /// Its command, as the server and as the engine calls it.
  Set<String> get _commands => switch (this) {
    nick => const {'NICK', 'set_nick'},
    realName => const {'SETNAME', 'set_realname'},
    bot => const {'MODE', 'set_mode'},
    displayName ||
    avatar ||
    color ||
    status ||
    pronouns ||
    homepage => const {'METADATA', 'set_metadata'},
  };

  /// The replies that refuse a nick or a mode of ours.
  Set<String> get _errors => switch (this) {
    nick => const {
      '430', '431', '432', '433', '435', '436', '437', '438', '447', '484', //
    },
    bot => const {'472', '481', '501', '502'},
    realName ||
    displayName ||
    avatar ||
    color ||
    status ||
    pronouns ||
    homepage => const {},
  };
}

Capability? metadataIn(ClientState state) =>
    state.caps.where((cap) => cap.name == 'draft/metadata-2').firstOrNull;

/// Whether a new real name counts before the next connection.
bool canRename(ClientState state) => _has(state, 'setname');

bool _has(ClientState state, String capability) =>
    state.caps.any((cap) => cap.name == capability);

String? _botModeIn(ClientState state) => switch (state.isupport['BOT']) {
  final mode? when mode.length == 1 => mode,
  _ => null,
};

int? _numberIn(ClientState state, String token) =>
    int.tryParse(state.isupport[token] ?? '');

int? _longestValueIn(ClientState state) =>
    switch (RegExp(r'(?:^|,)max-value-bytes=(\d+)')
        .firstMatch(metadataIn(state)?.value ?? '')) {
      final match? => int.tryParse(match[1]!),
      null => null,
    };
