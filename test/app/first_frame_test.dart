import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/app/shell/list_pane.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/servers/server_tile.dart';
import 'package:obby_mobile/ui/panes/list_divider.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';

import '../let_work.dart';
import 'saved_app.dart';

void main() {
  testWidgets('the first frame has the saved servers and channels', (
    tester,
  ) async {
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) {
        saveServer(values, 'one', name: 'Fernwood', channels: ['#b', '#a']);
        saveServer(values, 'two', name: 'Dunes');
        values.of(Setting.openServer).value = 'one';
        values.of(Setting.channelTree, server: 'one').value = const OrderTree()
            .including(['#a', '#b'])
            .toJson();
      }),
    );
    await tester.pumpWidget(offlineApp(folders));
    expect(find.text('Fernwood'), findsOneWidget);
    expect(find.text('D'), findsOneWidget);
    expect(find.text('maya'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('a')).dy,
      lessThan(tester.getTopLeft(find.text('b')).dy),
    );
  });

  testWidgets('connecting stays quiet, then shows once in the rail and once in '
      'the header', (tester) async {
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) {
        saveServer(values, 'one', name: 'Fernwood', channels: ['#tea']);
        values.of(Setting.openServer).value = 'one';
      }),
    );
    await tester.pumpWidget(offlineApp(folders));
    final ring = find.byType(CircularProgressIndicator);
    void expectNoTrouble() {
      expect(find.text('Offline'), findsNothing);
      expect(find.text('Not connected'), findsNothing);
      expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
    }

    await tester.pump(const Duration(milliseconds: 1900));
    expect(ring, findsNothing);
    expect(find.text('Connecting'), findsNothing);
    expect(find.text('localhost'), findsOneWidget);
    expectNoTrouble();

    await tester.pump(const Duration(milliseconds: 200));
    expect(ring, findsOneWidget);
    expect(find.text('Connecting'), findsOneWidget);
    expectNoTrouble();
  });

  testWidgets('the chat that was open last opens again', (tester) async {
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) {
        saveServer(values, 'one', name: 'Fernwood', channels: ['#Tea']);
        values.of(Setting.openServer).value = 'one';
        values.of(Setting.openChat, server: 'one').value = '#Tea';
      }),
    );
    await tester.pumpWidget(offlineApp(folders));
    expect(
      find.widgetWithText(ChatHeader, 'Tea').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('the list keeps its width', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1180, 820);
    addTearDown(tester.view.reset);
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) {
        saveServer(values, 'one');
        values.of(Setting.openServer).value = 'one';
        values.of(Setting.listWidth).value = 380;
      }),
    );
    await tester.pumpWidget(offlineApp(folders));
    expect(tester.getSize(find.byType(ListPane)).width, 380);
    await tester.drag(find.byType(ListDivider), const Offset(40, 0));
    await tester.pump();
    expect(tester.getSize(find.byType(ListPane)).width, 420);
    final startup = tester.state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    expect(startup.values.of(Setting.listWidth).value, 420);
  });

  testWidgets('without servers the app opens on Home, and asks no host', (
    tester,
  ) async {
    final asked = <String>[];
    final network = GateNetwork(
      lookup: (host) async {
        asked.add(host);
        throw const SocketException('offline');
      },
    );
    await tester.pumpWidget(ObbyApp(newFolders(), gateNetwork: network));
    expect(
      find.text('Discover the world of IRC with Obby').hitTestable(),
      findsOneWidget,
    );
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(find.byType(StoneTile), findsWidgets);
    expect(asked, isEmpty);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.letWorkUntil(() => asked.isNotEmpty);
    expect(asked, ['raw.githubusercontent.com']);
  });

  testWidgets('settings we cannot read can be tried again', (tester) async {
    final folders = newFolders();
    await tester.runAsync(
      () => saveValues(folders, (values) => saveServer(values, 'one')),
    );
    final path = folders.values.path;
    Process.runSync('chmod', ['000', path]);
    await tester.pumpWidget(offlineApp(folders));
    expect(find.text('Could not read your settings'), findsOneWidget);
    Process.runSync('chmod', ['600', path]);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Could not read your settings'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('localhost')), findsOneWidget);
  });
}
