import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/panes/pane_pager.dart';

/// The home route: the list, the open chat and whatever is open beside it.
///
/// A wide window without an open server has room for the list alone, so give
/// [list] a global key to keep its state.
class AppShell extends StatelessWidget {
  const new({
    required this.state,
    required this.list,
    required this.chat,
    required this.side,
    super.key,
  });

  final ShellState state;
  final Widget list;
  final Widget chat;
  final Widget Function(SidePane side) side;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => Scaffold(
      resizeToAvoidBottomInset: false,
      body: state.server == null && !isCompact(MediaQuery.of(context))
          ? list
          : PanePager(
              controller: state.panes,
              listWidth: state.listWidth,
              onListWidthChanged: (width) => state.listWidth = width,
              list: list,
              chat: chat,
              side: switch (state.side) {
                final open? => Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final pane in [?state.behind, open])
                      Offstage(
                        key: ValueKey(pane),
                        offstage: pane != open,
                        child: TickerMode(
                          enabled: pane == open,
                          child: ExcludeFocus(
                            excluding: pane != open,
                            child: side(pane),
                          ),
                        ),
                      ),
                  ],
                ),
                null => null,
              },
            ),
    ),
  );
}
