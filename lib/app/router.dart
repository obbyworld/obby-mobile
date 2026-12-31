import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The shell is the home route and every full screen sits on top of it, so the
/// panes stay alive underneath and back always ends at them.
///
/// A location never names a chat. It holds what is on top of the shell, and
/// each screen carries the server or channel it was opened for in its path.
///
/// [frame] stands around the shell and those screens, and [aboveFrame] covers
/// all of it. [insideFrame] is the navigator of the shell and those screens.
///
/// Links from outside never reach this router: the platform's own link routing
/// is off, and the start location ignores the one the platform passes.
GoRouter obbyRouter({
  required Widget shell,
  required Widget Function(Widget child) frame,
  GlobalKey<NavigatorState>? insideFrame,
  List<RouteBase> screens = const [],
  List<RouteBase> aboveFrame = const [],
}) => GoRouter(
  initialLocation: '/',
  overridePlatformDefaultLocation: true,
  routes: [
    ShellRoute(
      navigatorKey: insideFrame,
      // The outer navigator tells the system whether back is for us, and it
      // knows nothing about the panes without this.
      builder: (_, _, child) => NavigatorPopHandler(child: frame(child)),
      routes: [GoRoute(path: '/', builder: (_, _) => shell, routes: screens)],
    ),
    ...aboveFrame,
  ],
);
