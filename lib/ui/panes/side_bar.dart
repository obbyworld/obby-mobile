import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';

/// The top of what the side pane shows, with the button that leaves it.
class SideBar extends StatelessWidget {
  const new({
    required this.onClose,
    required this.child,
    this.onBack,
    super.key,
  });

  final VoidCallback onClose;

  /// Goes back to something else than the chat.
  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final panes = PaneScope.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 16, 8),
      child: Row(
        children: [
          if (panes.sideDocked)
            CloseButton(onPressed: onClose)
          else
            BackButton(onPressed: onBack ?? panes.controller.back),
          Expanded(child: child),
        ],
      ),
    );
  }
}
