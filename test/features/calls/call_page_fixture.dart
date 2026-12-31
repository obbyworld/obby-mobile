import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/calls/call_bar.dart';
import 'package:obby_mobile/features/calls/call_page.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

import '../../engine/calls/call_stage.dart';
import '../members/members_fixture.dart' show Look;

/// An app with nothing but a call. It shows the page of the call, or only the
/// bar above something else.
Future<void> openCall(
  WidgetTester tester,
  CallStage stage, {
  bool isPageOpen = true,
  Look look = const Look(),
}) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = look.size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = look.textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final navigator = GlobalKey<NavigatorState>();
  void open() => navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => CallPage(
        stage.calls,
        picturesOf: (_) =>
            (_, _, fallback) => fallback,
      ),
    ),
  );
  await tester.pumpWidget(
    Provider<ValueStore>.value(
      value: stage.phone.values,
      child: MaterialApp(
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: obbyTheme(look.brightness),
        locale: look.locale,
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) => Directionality(
          textDirection: look.direction ?? Directionality.of(context),
          child: child!,
        ),
        home: CallFrame(
          stage.calls,
          onOpen: open,
          child: const Scaffold(body: Center(child: Text('Another chat'))),
        ),
      ),
    ),
  );
  if (isPageOpen) open();
  await stage.settle();
  await tester.pump(const Duration(seconds: 1));
}
