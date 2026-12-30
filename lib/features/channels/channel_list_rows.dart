import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';

/// The height of every kind of row, worked out from the text size alone.
@immutable
final class ChannelListMetrics {
  factory of(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) =>
        scaler.scale(style!.fontSize!) * style.height!;
    double row(double content) => (content + 2 * _padding)
        .clamp(kMinInteractiveDimension, double.infinity)
        .ceilToDouble();
    return ChannelListMetrics._(
      oneLine: row(line(text.titleMedium)),
      twoLines: row(line(text.titleMedium) + line(text.bodySmall)),
      header: row(line(text.titleSmall)),
    );
  }

  const new _({
    required this.oneLine,
    required this.twoLines,
    required this.header,
  });

  static const _padding = 6.0;

  final double oneLine;
  final double twoLines;
  final double header;
}

/// The flat list behind the pane, with a lookup from row id to its chat.
final class ChannelListRows {
  new(this.model, ChannelListMetrics metrics)
    : channels = {
        for (final target in model.targets)
          if (target.isChannel) model.fold(target.name): target,
      },
      directs = {
        for (final target in model.targets)
          if (!target.isChannel) model.fold(target.name): target,
      },
      _people = {
        for (final target in model.targets)
          model.fold(target.name): ?target.person,
      },
      _watched = {
        for (final watched in model.state.watched) watched.nick: watched,
      } {
    order = model.order.including([...channels.keys, ...directs.keys]);
    rows = [
      ReorderRow.fixed(channelsHeader, extent: metrics.header),
      for (final node in order.nodes)
        ...switch (node) {
          OrderItem(:final id) => _channelRows([id], metrics),
          OrderFolder() => [
            ReorderRow.group(
              node.id,
              extent: metrics.header,
              scope: channelScope,
              open: node.open,
            ),
            ..._channelRows(node.items, metrics, group: node.id),
          ],
        },
      const ReorderRow.fixed(channelsEnd, extent: 16),
      ReorderRow.fixed(directsHeader, extent: metrics.header),
      if (model.showsDirects) ...[
        ..._directRows(metrics, pinned: true),
        ..._directRows(metrics, pinned: false),
      ],
      const ReorderRow.fixed(directsEnd, extent: 16),
      ReorderRow.fixed(ChannelListModel.noticesId, extent: metrics.oneLine),
    ];
  }

  static const channelScope = 'channels';
  static const channelsHeader = 'row channels';
  static const channelsEnd = 'row channels end';
  static const directsHeader = 'row directs';
  static const directsEnd = 'row directs end';

  final ChannelListModel model;
  final Map<CaseFolded, TargetSummary> channels;
  final Map<CaseFolded, TargetSummary> directs;
  final Map<CaseFolded, Person> _people;
  final Map<CaseFolded, Watched> _watched;
  late final OrderTree order;
  late final List<ReorderRow> rows;

  OrderFolder? folder(String id) =>
      order.folders.where((folder) => folder.id == id).firstOrNull;

  Unread unreadOf(CaseFolded id) {
    final target = channels[id] ?? directs[id]!;
    return model.unread[id] ??
        (unread: target.unread, mentions: target.mentions);
  }

  Person? personOf(CaseFolded nick) => _people[nick];

  Presence? presence(CaseFolded nick) =>
      presenceOf(_people[nick], _watched[nick]);

  /// The server only says who is in the call we are in ourselves.
  List<VoiceParticipant> callers(CaseFolded channel) =>
      switch (model.state.call) {
        final call? when model.fold(call.channel) == channel => [
          ...call.participants.values,
        ],
        _ => const [],
      };

  String detail(CaseFolded id) => detailOf(channels[id] ?? directs[id]!);

  bool isLocked(CaseFolded id) =>
      channels.containsKey(id) && needsKey(channels[id]!);

  bool _hasSecondLine(CaseFolded id) =>
      model.muted.contains(id) ||
      isLocked(id) ||
      callers(id).isNotEmpty ||
      hasDetail(channels[id] ?? directs[id]!);

  /// What the channels of a folder have together, without the muted ones.
  Unread unreadIn(OrderFolder folder) {
    var unread = 0;
    var mentions = 0;
    for (final id in folder.items) {
      if (!channels.containsKey(id) || model.muted.contains(id)) continue;
      final count = unreadOf(id);
      unread += count.unread;
      mentions += count.mentions;
    }
    return (unread: unread, mentions: mentions);
  }

  Iterable<ReorderRow> _channelRows(
    List<String> ids,
    ChannelListMetrics metrics, {
    String? group,
  }) => [
    for (final id in ids)
      if (channels.containsKey(id))
        ReorderRow.item(
          id,
          extent: _hasSecondLine(id) ? metrics.twoLines : metrics.oneLine,
          scope: channelScope,
          group: group,
          showsWhenClosed: id == model.selectedId,
        ),
  ];

  Iterable<ReorderRow> _directRows(
    ChannelListMetrics metrics, {
    required bool pinned,
  }) => [
    for (final node in order.nodes)
      if (directs.containsKey(node.id) &&
          model.pinned.contains(node.id) == pinned)
        ReorderRow.item(
          node.id,
          extent: _hasSecondLine(node.id) ? metrics.twoLines : metrics.oneLine,
          scope: pinned ? 'pinned' : 'directs',
        ),
  ];
}
