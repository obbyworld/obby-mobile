import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

enum SidePane { members, profile, bot, search }

/// What is open. Every window size draws the same state, so a resize changes
/// nothing here.
///
/// The selected chat and the visible pane are separate: a chat stays selected
/// while the list is on screen. [panes] knows which pane that is.
class ShellState extends ChangeNotifier {
  new({required TickerProvider vsync}) : panes = PaneController(vsync: vsync);

  final PaneController panes;

  /// Null while Home is open.
  String? get server => _server;
  String? _server;

  /// The channel or the person, as the server spells it.
  String? get chat => _chat;
  String? _chat;

  /// What the side pane holds, visible or not.
  SidePane? get side => _side;
  SidePane? _side;

  double get listWidth => _listWidth;
  double _listWidth = PaneLayout.minListWidth;
  set listWidth(double width) {
    _listWidth = width;
    notifyListeners();
  }

  /// Shows the chats of a server, with the [chat] that was open there last.
  void openServer(String? server, {String? chat}) {
    if (server == _server) return;
    _server = server;
    _chat = chat;
    _side = null;
    notifyListeners();
  }

  /// The open chat goes by another name now.
  void renameChat(String chat) {
    _chat = chat;
    notifyListeners();
  }

  /// The message to go to in the open chat, until it is on the way.
  final goal = ValueNotifier<SearchHit?>(null);

  /// Leave [side] out for a chat that has no member list.
  void openChat({
    required String server,
    required String chat,
    SidePane? side,
    SearchHit? goal,
  }) {
    this.goal.value = goal;
    if (server != _server || chat != _chat) {
      _server = server;
      _chat = chat;
      _side = side;
      notifyListeners();
    }
    panes.show(Pane.chat);
  }

  void closeChat() {
    _chat = _side = null;
    notifyListeners();
    panes.show(Pane.list);
  }

  void closeSide() {
    _side = null;
    notifyListeners();
    panes.show(Pane.chat);
  }

  /// Shows the channels of the open server, to pick one from.
  void findChannels() {
    _chat = _side = null;
    notifyListeners();
    panes.show(Pane.chat);
  }

  void openSide(SidePane side) {
    _side = side;
    notifyListeners();
    panes.show(Pane.side);
  }

  @override
  void dispose() {
    goal.dispose();
    panes.dispose();
    super.dispose();
  }
}
