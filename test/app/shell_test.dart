import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/shell/app_shell.dart';
import 'package:obby_mobile/app/shell/shell_state.dart';
import 'package:obby_mobile/ui/panes/pane_layout.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../tool/demo/panes.dart';
import 'saved_app.dart';

void main() {
  Future<PanesDemoState> pumpDemo(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PanesDemo());
    await tester.pumpAndSettle();
    return tester.state<PanesDemoState>(find.byType(PanesDemo));
  }

  String location(PanesDemoState demo) =>
      demo.router.routerDelegate.currentConfiguration.uri.path;

  testWidgets('back closes the top thing first', (tester) async {
    final demo = await pumpDemo(tester);
    demo.shell.openChat(
      server: 'Libera',
      chat: '#flutter',
      side: SidePane.members,
    );
    await tester.pumpAndSettle();
    demo.shell.openSide(SidePane.profile);
    await tester.pumpAndSettle();
    demo.router.push('/servers/Libera/settings').ignore();
    await tester.pumpAndSettle();
    showObbySheet<void>(
      tester.element(find.text('Libera settings')),
      child: const Text('a sheet'),
    ).ignore();
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('a sheet'), findsNothing);
    expect(find.text('Libera settings'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Libera settings'), findsNothing);
    expect(demo.shell.panes.pane, Pane.side);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(demo.shell.panes.pane, Pane.chat);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(demo.shell.panes.pane, Pane.list);
    expect(demo.shell.chat, '#flutter');
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('back stays ours after a sheet over the chat', (tester) async {
    Object? isOurs;
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          isOurs = call.arguments;
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final demo = await pumpDemo(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    demo.shell.openChat(server: 'Libera', chat: '#flutter');
    await tester.pumpAndSettle();
    expect(isOurs, isTrue);

    showObbySheet<void>(
      tester.element(find.byType(AppShell)),
      child: const Text('a sheet'),
    ).ignore();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('a sheet'), findsNothing);
    expect(isOurs, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(demo.shell.panes.pane, Pane.list);
    expect(isOurs, isFalse);
  });

  testWidgets('a screen shows what it was opened for', (tester) async {
    final demo = await pumpDemo(tester);
    demo.router.push('/servers/Libera/settings').ignore();
    await tester.pumpAndSettle();
    demo.shell.openServer('OFTC');
    await tester.pumpAndSettle();
    expect(find.text('Libera settings'), findsOneWidget);
  });

  testWidgets('the panes stay alive under a screen', (tester) async {
    final demo = await pumpDemo(tester);
    await tester.drag(find.text('#channel-3'), const Offset(0, -900));
    await tester.pumpAndSettle();
    final visible = find.textContaining('#channel-').hitTestable();
    final before = tester.widget<Text>(visible.first).data;
    demo.router.push('/media').ignore();
    await tester.pumpAndSettle();
    demo.router.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(visible.first).data, before);
  });

  testWidgets('the start location comes from us and not from a link', (
    tester,
  ) async {
    tester.platformDispatcher.defaultRouteNameTestValue = '/media';
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    expect(location(await pumpDemo(tester)), '/');
  });

  test('a release may use the network', () {
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('"android.permission.INTERNET"'),
    );
  });

  test('the platforms leave links to us', () {
    final [_, activity, ...] = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync()
        .split('<activity');
    expect(
      activity,
      matches(
        RegExp(
          r'android:name="flutter_deeplinking_enabled"\s+android:value="false"'
          '[^]*</activity>',
        ),
      ),
      reason: 'Flutter reads it from the activity alone',
    );
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      matches(RegExp(r'<key>FlutterDeepLinkingEnabled</key>\s*<false/>')),
    );
  });

  testWidgets('another server closes the chat and its side pane', (
    tester,
  ) async {
    final shell = (await pumpDemo(tester)).shell..openServer('OFTC');
    expect((shell.server, shell.chat, shell.side), ('OFTC', null, null));
  });

  for (final width in [320.0, 390.0, 673.0, 720.0, 840.0, 1280.0]) {
    for (final text in [1.0, 2.0]) {
      testWidgets('every pane fits at $width with ${text}x text', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final demo = await pumpDemo(tester, size: Size(width, 800));
        for (final pane in Pane.values) {
          demo.shell.panes.show(pane);
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        }
        semantics.dispose();
      });
    }
  }

  testWidgets('the app starts on the list', (tester) async {
    await tester.pumpWidget(offlineApp(newFolders()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Navigator), findsWidgets);
    expect(
      GoRouter.of(tester.element(find.byType(Navigator).last)).state.uri.path,
      '/',
    );
  });

  testWidgets('a pane can show a snack bar over the panes', (tester) async {
    final state = ShellState(vsync: tester, hasMembers: (_, _) => false);
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: obbyTheme(Brightness.dark),
        home: AppShell(
          state: state,
          list: const Text('the list'),
          chat: const SizedBox(),
          side: (_) => const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.text('the list')))
        .showSnackBar(const SnackBar(content: Text('Moved')));
    await tester.pumpAndSettle();
    expect(find.text('Moved'), findsOneWidget);
  });
}
