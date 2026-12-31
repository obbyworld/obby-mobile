import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/theme/motion.dart';

/// Opens [child] as tall as its content: a bottom sheet on a small window and a
/// dialog on a wide one. [name] is the name of its route.
Future<T?> showObbySheet<T>(
  BuildContext context, {
  required Widget child,
  String? title,
  String? name,
}) => isCompact(MediaQuery.of(context))
    ? _showSheet(
        context,
        (context) => SafeArea(
          child: SingleChildScrollView(child: _Titled(title, child: child)),
        ),
        name: name,
      )
    : _showDialog(
        context,
        title,
        (context) => SingleChildScrollView(child: child),
        name: name,
      );

/// Opens a list at half the window, or in a dialog on a wide one. Give the
/// scroll controller to the list, so a drag on it moves the sheet at its top.
Future<T?> showObbyListSheet<T>(
  BuildContext context, {
  required ScrollableWidgetBuilder builder,
  String? title,
  String? name,
}) => isCompact(MediaQuery.of(context))
    ? _showSheet(
        context,
        (context) => _ListSheet(
          builder: (context, scroll) =>
              _Titled(title, child: builder(context, scroll)),
        ),
        name: name,
      )
    : _showDialog(
        context,
        title,
        (context) => builder(context, PrimaryScrollController.of(context)),
        name: name,
        // A list takes all the height it gets.
        maxHeight: 560,
      );

class _ListSheet extends StatefulWidget {
  const new({required this.builder});

  final ScrollableWidgetBuilder builder;

  @override
  State<_ListSheet> createState() => _ListSheetState();
}

class _ListSheetState extends State<_ListSheet> {
  final _size = DraggableScrollableController();
  bool _hasKeyboard = false;

  /// Half of what a keyboard leaves shows next to nothing.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (hasKeyboard && !_hasKeyboard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_size.isAttached) return;
        if (reducesMotion(context)) return _size.jumpTo(1);

        _size.animateTo(
          1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      });
    }
    _hasKeyboard = hasKeyboard;
  }

  @override
  void dispose() {
    _size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    controller: _size,
    expand: false,
    minChildSize: 0,
    maxChildSize: 1,
    snap: true,
    snapSizes: const [0.5],
    builder: widget.builder,
  );
}

Future<T?> _showSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  String? name,
}) => showModalBottomSheet(
  context: context,
  routeSettings: RouteSettings(name: name),
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  sheetAnimationStyle: reducesMotion(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (context) => Padding(
    padding: MediaQuery.viewInsetsOf(context),
    child: builder(context),
  ),
);

Future<T?> _showDialog<T>(
  BuildContext context,
  String? title,
  WidgetBuilder builder, {
  String? name,
  double maxHeight = double.infinity,
}) => showDialog(
  context: context,
  routeSettings: RouteSettings(name: name),
  builder: (context) => Dialog(
    clipBehavior: Clip.antiAlias,
    constraints: BoxConstraints(maxWidth: 480, maxHeight: maxHeight),
    child: _Titled(
      title,
      action: const CloseButton(),
      child: Builder(builder: builder),
    ),
  ),
);

class _Titled extends StatelessWidget {
  const new(this.title, {required this.child, this.action});

  final String? title;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null || action != null)
        ListTile(
          title: Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              title ?? '',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          trailing: action,
        ),
      Flexible(child: child),
    ],
  );
}
