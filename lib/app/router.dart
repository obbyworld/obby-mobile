import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The shell is the home route and every full screen sits on top of it, so the
/// panes stay alive underneath and back always ends at them.
///
/// A location never names a chat. It holds what is on top of the shell, and
/// each screen carries the server or channel it was opened for in its path.
///
/// Links from outside never reach this router: the platform's own link routing
/// is off, and the start location ignores the one the platform passes.
GoRouter obbyRouter({
  required Widget shell,
  List<RouteBase> screens = const [],
}) => GoRouter(
  initialLocation: '/',
  overridePlatformDefaultLocation: true,
  routes: [
    GoRoute(path: '/', builder: (context, state) => shell, routes: screens),
  ],
);
