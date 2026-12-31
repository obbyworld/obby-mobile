import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/member_list.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

Future<void> openMembers(
  WidgetTester tester,
  Session session, {
  ValueChanged<String>? onPerson,
  Size size = const Size(360, 800),
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  Locale locale = const Locale('en'),
  TextDirection? direction,
  bool isDocked = false,
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final panes = PaneController(vsync: tester);
  addTearDown(panes.dispose);
  Widget list(BuildContext context) => Material(
    color: ObbyColors.of(context).pane,
    child: PaneScope(
      controller: panes,
      listDocked: isDocked,
      sideDocked: isDocked,
      child: MemberList(
        session: session,
        channel: '#tea',
        pictures: (_, _, fallback) => fallback,
        onClose: () {},
        onPerson: onPerson ?? (_) {},
      ),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: obbyTheme(brightness),
      locale: locale,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Builder(
        builder: (context) => Directionality(
          textDirection: direction ?? Directionality.of(context),
          child: list(context),
        ),
      ),
    ),
  );
  await settle(tester);
}

/// Waits for what the session reads. The answers come in real time, and what
/// waits for them goes on with the next frame.
Future<void> settle(WidgetTester tester) async {
  for (var turn = 0; turn < 5; turn++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
}
