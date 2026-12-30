import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/channel_list_rows.dart';
import 'package:obby_mobile/features/channels/chat_facts.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/channels/folder_name_dialog.dart';
import 'package:obby_mobile/features/channels/list_row.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_list.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The length over which the list fades out above the user panel.
const _fade = 24.0;

/// The chats of one network, in the reader's own order. Give it a key with the
/// id of the network, so nothing of one network stays when another opens.
class ChannelListPane extends StatefulWidget {
  const new({
    required this.model,
    required this.pictureBuilder,
    required this.onOpen,
    required this.onChannelOrderChanged,
    required this.onDirectOrderChanged,
    required this.onShowDirects,
    required this.onAddChannel,
    required this.onAddDirect,
    required this.onOpenNetworkMenu,
    required this.onOpenOwnMenu,
    required this.onSearch,
    required this.onMentions,
    this.actionsFor,
    this.strips = const [],
    super.key,
  });

  final ChannelListModel model;
  final PictureBuilder pictureBuilder;

  /// Opens a channel, a private chat or [ChannelListModel.noticesId].
  final ValueChanged<String> onOpen;
  final ValueChanged<OrderTree> onChannelOrderChanged;
  final ValueChanged<OrderTree> onDirectOrderChanged;
  final ValueChanged<bool> onShowDirects;
  final VoidCallback onAddChannel;
  final VoidCallback onAddDirect;
  final VoidCallback onOpenNetworkMenu;
  final VoidCallback onOpenOwnMenu;
  final VoidCallback onSearch;
  final VoidCallback onMentions;

  /// The actions of a channel or private chat, shown above the ones that move
  /// it.
  final List<RowAction> Function(String id)? actionsFor;

  /// One-line notes under the header, such as a lost connection.
  final List<Widget> strips;

  @override
  State<ChannelListPane> createState() => _ChannelListPaneState();
}

class _ChannelListPaneState extends State<ChannelListPane> {
  final _list = GlobalKey<ReorderListState>();

  ChannelListModel get _model => widget.model;
  OrderTree get _channelOrder => _model.channelOrder.including(_ids(true));

  Iterable<CaseFolded> _ids(bool isChannel) => _model.targets
      .where((target) => target.isChannel == isChannel)
      .map((target) => _model.fold(target.name));

  void _move(ReorderMove move) {
    if (_ids(false).contains(move.id)) {
      final order = _model.directOrder.including(_ids(false));
      widget.onDirectOrderChanged(order.place(move.id, move.to));
    } else {
      widget.onChannelOrderChanged(_channelOrder.place(move.id, move.to));
    }
  }

  void _setFolderOpen(String id, {required bool open}) =>
      widget.onChannelOrderChanged(_channelOrder.setFolderOpen(id, open: open));

  void _showActions(ChannelListRows rows, String id) {
    final folder = rows.folder(id);
    final target = rows.channels[id] ?? rows.directs[id];
    unawaited(
      showRowSheet(
        context,
        title: folder?.name ?? (target == null ? '' : titleOf(target)),
        subtitle: target == null ? '' : rows.detail(id),
        actions: [
          if (folder == null) ...?widget.actionsFor?.call(id),
          if (folder != null) ..._folderActions(folder),
          ...moveActions(
            context,
            _list.currentState!,
            id,
            onMoveToFolder: target?.isChannel != true
                ? null
                : () => _pickFolder(id),
          ),
        ],
      ),
    );
  }

  List<RowAction> _folderActions(OrderFolder folder) {
    final l10n = L10n.of(context);
    return [
      RowAction(
        label: l10n.channelsRenameFolder,
        icon: Icons.edit_rounded,
        onPressed: () => _renameFolder(folder.id),
      ),
      RowAction(
        label: l10n.channelsDeleteFolder,
        icon: Icons.folder_delete_rounded,
        isDanger: true,
        onPressed: () =>
            widget.onChannelOrderChanged(_channelOrder.deleteFolder(folder.id)),
      ),
    ];
  }

  Future<void> _renameFolder(String id) async {
    final folder = _channelOrder.folders.where((f) => f.id == id).firstOrNull;
    if (folder == null) return;
    final name = await showFolderNameDialog(context, folder.name);
    if (name == null || !mounted) return;
    widget.onChannelOrderChanged(_channelOrder.renameFolder(id, name));
  }

  void _pickFolder(String channel) {
    final l10n = L10n.of(context);
    final order = _channelOrder;
    final current = order.folderOf(channel);
    unawaited(
      showRowSheet(
        context,
        title: l10n.reorderMoveToFolder,
        actions: [
          for (final folder in order.folders)
            RowAction(
              label: folder.name,
              icon: Icons.folder_rounded,
              isChecked: folder.id == current?.id,
              onPressed: () => folder.id == current?.id
                  ? null
                  : _list.currentState?.moveTo(
                      channel,
                      Placement(group: folder.id),
                    ),
            ),
          RowAction(
            label: l10n.channelsCreateFolder,
            icon: Icons.create_new_folder_rounded,
            onPressed: () => _createFolder(channel),
          ),
          if (current != null)
            RowAction(
              label: l10n.channelsRemoveFromFolder,
              icon: Icons.folder_off_rounded,
              onPressed: () => _list.currentState?.moveTo(
                channel,
                Placement(before: current.id),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _createFolder(String channel) async {
    final name = await showFolderNameDialog(
      context,
      L10n.of(context).channelsNewFolder,
    );
    if (name == null || !mounted) return;
    widget.onChannelOrderChanged(
      _channelOrder.createFolder(name, holding: channel),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final rows = ChannelListRows(_model, ChannelListMetrics.of(context));
    return Material(
      color: colors.pane,
      child: SafeArea(
        left: false,
        right: false,
        child: Column(
          children: [
            NetworkHeader(
              name: _model.networkName,
              host: _model.host,
              phase: _model.state.phase,
              onOpenMenu: widget.onOpenNetworkMenu,
            ),
            ...widget.strips,
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ReorderList(
                    key: _list,
                    rows: rows.rows,
                    background: colors.pane,
                    groupIndent: folderIndent,
                    groupName: (id) => rows.folder(id)!.name,
                    padding: const EdgeInsets.fromLTRB(
                      rowMargin,
                      0,
                      rowMargin,
                      _fade,
                    ),
                    onMove: _move,
                    moveToGroup: (id) => rows.channels.containsKey(id)
                        ? () => _pickFolder(id)
                        : null,
                    onGroupOpened: (id) => _setFolderOpen(id, open: true),
                    onActions: (id, _) => _showActions(rows, id),
                    builder: (context, row, phase) =>
                        _row(L10n.of(context), rows, row, phase),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: IgnorePointer(
                      child: Container(
                        height: _fade,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              colors.pane.withValues(alpha: 0),
                              colors.pane,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: UserPanel(
                me: _model.state.me,
                phase: _model.state.phase,
                pictureBuilder: widget.pictureBuilder,
                mentions: _model.mentions,
                onOpenMenu: widget.onOpenOwnMenu,
                onSearch: widget.onSearch,
                onMentions: widget.onMentions,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(L10n l10n, ChannelListRows rows, ReorderRow row, RowPhase phase) {
    final model = rows.model;
    final id = row.id;
    if (rows.channels.containsKey(id) || rows.directs.containsKey(id)) {
      return ChatRow(
        rows: rows,
        id: id,
        phase: phase,
        pictureBuilder: widget.pictureBuilder,
        onTap: () => widget.onOpen(id),
        onOptions: () => _showActions(rows, id),
      );
    }
    if (rows.folder(id) case final folder?) {
      return FolderRow(
        folder: folder,
        isOpen: row.open && phase != RowPhase.lifted,
        total: rows.unreadIn(folder),
        phase: phase,
        onTap: () => _setFolderOpen(id, open: !folder.open),
        onOptions: () => _showActions(rows, id),
      );
    }
    return switch (id) {
      ChannelListRows.channelsHeader => SectionHeader(
        title: l10n.channelsHeading,
        addLabel: l10n.channelsAddChannel,
        onAdd: widget.onAddChannel,
      ),
      ChannelListRows.directsHeader => SectionHeader(
        title: l10n.channelsPrivateMessages,
        addLabel: l10n.channelsOpenPrivateChat,
        onAdd: widget.onAddDirect,
        isOpen: model.showsDirects,
        onToggle: () => widget.onShowDirects(!model.showsDirects),
      ),
      ChannelListModel.noticesId => NoticesRow(
        isNew: model.hasNewNotices,
        hasAlerts: model.hasAlerts,
        isSelected: id == model.selectedId,
        onTap: () => widget.onOpen(id),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}
