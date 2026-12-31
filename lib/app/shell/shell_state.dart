import 'package:flutter/widgets.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';

enum SidePane { members, profile, search }

/// What is open. Every window size draws the same state, so a resize changes
/// nothing here.
///
/// The selected chat and the visible pane are separate: a chat stays selected
/// while the list is on screen. [panes] knows which pane that is.
class ShellState extends ChangeNotifier {
  new({required this._vsync, required this._hasMembers});

  final TickerProvider _vsync;
  late final panes = PaneController(
    vsync: _vsync,
    backInSide: () => behind == null ? null : _leavePerson,
  );

  /// Whether a chat has a member list, which is then at its side.
  final bool Function(String server, String chat) _hasMembers;

  /// Null while Home is open.
  String? get server => _server;
  String? _server;

  /// The channel or the person, as the server spells it.
  String? get chat => _chat;
  String? _chat;

  /// What the side pane holds, visible or not.
  SidePane? get side => _side;
  SidePane? _side;

  /// The nick of whom [SidePane.profile] is about.
  String? get person => _person;
  String? _person;

  /// Another one for each time that the reader asks for a person, since two of
  /// them can have the same nick, one after the other.
  int get visit => _visit;
  int _visit = 0;

  /// What the profile took the place of, to go back to.
  SidePane? get behind => _side == .profile ? _behindPerson : null;
  SidePane? _behindPerson;

  /// Whether the reader wants the members beside a channel.
  bool _showsMembers = true;

  SidePane? get _usualSide => switch ((_server, _chat)) {
    (final server?, final chat?)
        when _showsMembers && _hasMembers(server, chat) =>
      .members,
    _ => null,
  };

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
    _side = _usualSide;
    notifyListeners();
  }

  /// The open chat goes by another name now.
  void renameChat(String chat) {
    _chat = chat;
    notifyListeners();
  }

  /// The message to go to in the open chat, until it is on the way.
  final goal = ValueNotifier<SearchHit?>(null);

  /// What to write in the open chat, for the reader to send.
  final line = ValueNotifier<({String chat, String text})?>(null);

  void openChat({
    required String server,
    required String chat,
    SidePane? side,
    SearchHit? goal,
    String? line,
  }) {
    this.goal.value = goal;
    this.line.value = line == null ? null : (chat: chat, text: line);
    if (server != _server || chat != _chat) {
      _server = server;
      _chat = chat;
      _side = side ?? _usualSide;
      notifyListeners();
    }
    panes.show(Pane.chat);
  }

  void closeChat() {
    _chat = _side = null;
    notifyListeners();
    panes.show(Pane.list);
  }

  void openPerson(String nick) {
    if (!panes.showsSide) {
      _behindPerson = null;
    } else if (_side != .profile) {
      _behindPerson = _side;
    }
    _person = nick;
    _visit++;
    openSide(.profile);
  }

  void _leavePerson() {
    _side = behind;
    notifyListeners();
  }

  void closeSide() {
    if (behind != null) return _leavePerson();
    if (_side == .members) _showsMembers = false;
    _side = _usualSide;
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
    if (side == .members) _showsMembers = true;
    _side = side;
    notifyListeners();
    panes.show(Pane.side);
  }

  @override
  void dispose() {
    goal.dispose();
    line.dispose();
    panes.dispose();
    super.dispose();
  }
}
