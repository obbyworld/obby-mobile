import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/member_list.dart';
import 'package:obby_mobile/features/members/person_profile.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import 'people.dart';

Future<void> openMembers(
  WidgetTester tester,
  Session session, {
  ValueChanged<String>? onPerson,
  ValueChanged<String>? onMore,
  bool isDocked = false,
  Look look = const Look(),
}) => openPane(
  tester,
  MemberList(
    session: session,
    channel: '#tea',
    pictures: (_, _, fallback) => fallback,
    onClose: () {},
    onPerson: onPerson ?? (_) {},
    onMore: onMore ?? (_) {},
    address: () => null,
  ),
  isDocked: isDocked,
  look: look,
);

Future<void> openProfile(
  WidgetTester tester,
  Server server, {
  String nick = 'bookworm',
  ValueChanged<String>? onChannel,
  ValueChanged<String>? onLink,
  VoidCallback? Function(String nick, BotCommand command)? runnerOf,
  Look look = const Look(),
}) => openPane(
  tester,
  SafeArea(
    child: SingleChildScrollView(
      child: PersonProfile(
        session: server.session,
        nick: nick,
        channel: null,
        pictures: (_, _, fallback) => fallback,
        actionsFor: (nick) => [
          RowAction(
            label: 'Write to $nick',
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: () {},
          ),
        ],
        onChannel: onChannel ?? (_) {},
        onLink: onLink ?? (_) {},
        runnerOf: runnerOf ?? (_, _) => null,
      ),
    ),
  ),
  look: look,
);

/// How the window looks.
final class Look {
  const new({
    this.size = const Size(360, 800),
    this.brightness = Brightness.dark,
    this.textScale = 1,
    this.locale = const Locale('en'),
    this.direction,
  });

  final Size size;
  final Brightness brightness;
  final double textScale;
  final Locale locale;
  final TextDirection? direction;
}

Future<void> openPane(
  WidgetTester tester,
  Widget pane, {
  bool isDocked = false,
  Look look = const Look(),
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = look.size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = look.textScale;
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
      child: pane,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: obbyTheme(look.brightness),
      locale: look.locale,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Builder(
        builder: (context) => Directionality(
          textDirection: look.direction ?? Directionality.of(context),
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
  for (var turn = 0; turn < 10; turn++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
