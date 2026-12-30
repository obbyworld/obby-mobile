import 'package:flutter/widgets.dart';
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

  String? get server => _server;
  String? _server;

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

  void openServer(String server) {
    if (server == _server) return;
    _server = server;
    _chat = null;
    _side = null;
    notifyListeners();
  }

  /// Leave [side] out for a chat that has no member list.
  void openChat({
    required String server,
    required String chat,
    SidePane? side,
  }) {
    if (server != _server || chat != _chat) {
      _server = server;
      _chat = chat;
      _side = side;
      notifyListeners();
    }
    panes.show(Pane.chat);
  }

  void openSide(SidePane side) {
    _side = side;
    notifyListeners();
    panes.show(Pane.side);
  }

  @override
  void dispose() {
    panes.dispose();
    super.dispose();
  }
}
