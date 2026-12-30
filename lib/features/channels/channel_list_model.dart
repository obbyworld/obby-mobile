import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';

/// Builds the picture a channel or person has in its [metadata]. [fallback] is
/// what to show without one, or until it has loaded.
typedef PictureBuilder = Widget Function(
  BuildContext context,
  Map<String, String> metadata,
  Widget fallback,
);

typedef Unread = ({int unread, int mentions});

/// One network as the engine reports it, with what the reader set up beside
/// it.
///
/// Every id is a channel name or nick after [fold].
@immutable
final class ChannelListModel {
  const new({
    required this.networkId,
    required this.networkName,
    required this.host,
    required this.phase,
    required this.state,
    required this.targets,
    required this.fold,
    this.unread = const {},
    this.order = const OrderTree(),
    this.muted = const {},
    this.pinned = const {},
    this.showsDirects = true,
    this.hasNewNotices = false,
    this.hasAlerts = false,
    this.mentions = 0,
    this.selectedId,
  });

  /// The [selectedId] of the server notices.
  static const noticesId = 'row notices';

  final String networkId;
  final String networkName;
  final String host;

  /// How the connection is doing, where [state] cannot tell a server we are
  /// about to reach from one we lost.
  final ConnectionPhase phase;
  final ClientState state;
  final List<TargetSummary> targets;

  /// The case folding of this server.
  final CaseFolded Function(String name) fold;

  /// The counts that reach further back than those of [targets].
  final Map<CaseFolded, Unread> unread;

  /// The channels and their folders, and the private chats.
  final OrderTree order;
  final Set<CaseFolded> muted;
  final Set<CaseFolded> pinned;
  final bool showsDirects;
  final bool hasNewNotices;

  /// The server reported a problem in its notices.
  final bool hasAlerts;

  /// The mentions on every network, for the button in the user panel.
  final int mentions;

  /// The id of the open channel or private chat, or [noticesId].
  final String? selectedId;
}
