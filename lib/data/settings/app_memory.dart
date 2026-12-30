import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/settings/stored_value.dart';

/// Where the reader stopped in a chat.
@immutable
final class ScrollPosition {
  const new(int this.messageId, this.alignment);

  const new _newest() : messageId = null, alignment = 0;

  /// The chat follows the newest message.
  static const newest = ScrollPosition._newest();

  /// The id of the row in the saved history.
  final int? messageId;

  /// Where the message sits in the viewport, from 0 to 1.
  final double alignment;

  static Object toJson(ScrollPosition position) => {
    'message': position.messageId,
    'alignment': position.alignment,
  };

  static ScrollPosition? fromJson(Object? json) => switch (json) {
    {'message': final int id, 'alignment': final num alignment} =>
      ScrollPosition(id, alignment.toDouble()),
    _ => null,
  };
}

/// What the app remembers without a row on the settings page. Passwords and
/// channel keys are in the secret store.
enum AppMemory<T extends Object> implements StoredValue<T> {
  /// The ids of the servers, in the reader's order.
  servers<List<String>>([], Words()),
  openServer<String>('', Line()),

  serverName<String>('', Line(), ValueScope.server),
  host<String>('', Line(), ValueScope.server),
  port<int>(6697, Amount(), ValueScope.server),
  isSecure<bool>(true, Toggle(), ValueScope.server),

  /// The path of a WebSocket, or empty for a plain connection.
  webSocketPath<String>('', Line(), ValueScope.server),

  /// The reader agreed to send everything to this server unencrypted.
  allowsPlainText<bool>(false, Toggle(), ValueScope.server),
  nick<String>('', Line(), ValueScope.server),
  account<String>('', Line(), ValueScope.server),
  realName<String>('', Line(), ValueScope.server),
  isEnabled<bool>(true, Toggle(), ValueScope.server),

  /// The bouncer's own id of this network, or empty for any other server.
  bouncerNetwork<String>('', Line(), ValueScope.server),

  /// An ARGB colour, or 0 for our own choice.
  accentColour<int>(0, Amount(), ValueScope.server),
  dismissedStrips<List<String>>([], Words(), ValueScope.server),
  joinedChannels<List<String>>([], Words(), ValueScope.server),

  /// Order, folders and collapsed state of the channel list.
  channelTree<List<Object?>>([], Json(), ValueScope.server),
  pinnedChats<List<String>>([], Words(), ValueScope.server),
  openChat<String>('', Line(), ValueScope.server),

  scrollPosition<ScrollPosition>(
    ScrollPosition.newest,
    Parsed(ScrollPosition.toJson, ScrollPosition.fromJson),
    ValueScope.chat,
  );

  new(this.initial, this.kind, [this.scope = ValueScope.app]);

  @override
  final T initial;
  @override
  final ValueKind<T> kind;
  @override
  final ValueScope scope;
}
