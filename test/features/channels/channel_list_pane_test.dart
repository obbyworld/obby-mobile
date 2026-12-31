import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/channel_list_pane.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/channels/pane_bars.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/channels.dart';

final List<TargetSummary> _targets = [
  sampleTarget('#One', topic: 'First'),
  sampleTarget('#two', unread: 1),
  sampleTarget('#three', unread: 4, mentions: 2),
  sampleTarget('#four', unread: 9, mentions: 5),
  sampleTarget('^call'),
  sampleTarget('theo'),
  sampleTarget('ines'),
];

final OrderTree _inFolder = const OrderTree()
    .including(['#one', '#two', '#three', '#four', '^call'])
    .createFolder('Work', holding: '#two')
    .place('#three', const Placement(group: 'folder 1'))
    .place('#four', const Placement(group: 'folder 1'));

class _Pane extends StatefulWidget {
  const new({
    this.order = const OrderTree(),
    this.muted = const {},
    this.drafts = const {},
    this.selected,
    this.phase = ConnectionPhase.registered,
    this.direction = TextDirection.ltr,
    this.textScale = 1,
    this.pictureBuilder = _noPicture,
    super.key,
  });

  final OrderTree order;
  final Set<CaseFolded> muted;
  final Set<CaseFolded> drafts;
  final String? selected;
  final ConnectionPhase phase;
  final TextDirection direction;
  final double textScale;
  final AvatarBuilder pictureBuilder;

  static Widget _noPicture(
    BuildContext context,
    Map<String, String> metadata,
    Widget fallback,
  ) => fallback;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> {
  late OrderTree order = widget.order;
  late List<TargetSummary> targets = _targets;
  late String? selected = widget.selected;
  bool showsDirects = true;

  String network = 'net';

  void switchNetwork() => setState(() => network += 'x');

  void receive(List<TargetSummary> next) => setState(() => targets = next);

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: widget.textScale,
      maxScaleFactor: widget.textScale,
      child: Directionality(textDirection: widget.direction, child: child!),
    ),
    home: Scaffold(
      body: ChannelListPane(
        key: ValueKey(network),
        model: ChannelListModel(
          networkId: network,
          networkName: 'Fernwood',
          host: 'irc.fernwood.chat',
          phase: widget.phase,
          state: sampleState(widget.phase),
          targets: targets,
          unread: sampleUnread(targets),
          fold: (name) => name.toLowerCase(),
          order: order,
          muted: widget.muted,
          drafts: widget.drafts,
          showsDirects: showsDirects,
          selectedId: selected,
        ),
        pictureBuilder: widget.pictureBuilder,
        strips: const [Text('Strip')],
        onOpen: (id) => setState(() => selected = id),
        onOrderChanged: (next) => setState(() => order = next),
        onShowDirects: (shows) => setState(() => showsDirects = shows),
        onAddChannel: () {},
        onAddDirect: () {},
        onOpenNetworkMenu: () {},
        onOpenOwnMenu: () {},
        onSearch: () {},
        onMentions: () {},
      ),
    ),
  );
}

void _phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

_PaneState _state(WidgetTester tester) => tester.state(find.byType(_Pane));

Finder _marksIn(Type row) =>
    find.descendant(of: find.byType(row), matching: find.byType(Badge));

List<String?> _actionsOf(SemanticsFinder row) => [
  for (final id
      in row.evaluate().single.getSemanticsData().customSemanticsActionIds!)
    CustomSemanticsAction.getAction(id)!.label,
];

Future<void> _drag(WidgetTester tester, String from, String to) async {
  final way =
      tester.getCenter(find.text(to)) - tester.getCenter(find.text(from));
  final gesture = await tester.startGesture(tester.getCenter(find.text(from)));
  await tester.pump(const Duration(milliseconds: 410));
  for (var step = 1; step <= 10; step++) {
    await gesture.moveBy(way / 10);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('a closed folder adds up what its channels have, not the muted '
      'ones', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _Pane(
        order: _inFolder.setFolderOpen('folder 1', open: false),
        muted: const {'#four'},
      ),
    );
    expect(find.text('three'), findsNothing);
    expect(
      find.descendant(of: _marksIn(FolderRow), matching: find.text('2')),
      findsOneWidget,
    );
    await tester.tap(find.text('Work'));
    await tester.pump();
    expect(find.text('three'), findsOneWidget);
    expect(_marksIn(FolderRow), findsNothing);
  });

  testWidgets('a pencil stands before the unread mark of a chat with a draft, '
      'unless it is open', (tester) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    const pencil = Icons.edit_outlined;
    await tester.pumpWidget(
      const _Pane(drafts: {'#one', '#three', 'theo'}, selected: '#one'),
    );
    expect(find.byIcon(pencil), findsExactly(2));
    expect(find.semantics.byLabel('three, Draft, 2 mentions'), findsOne);
    expect(find.semantics.byLabel(RegExp('^theo, .*Draft')), findsOne);
    expect(find.semantics.byLabel(RegExp('^One.*Draft')), findsNothing);
    final mark = find.descendant(
      of: _marksIn(ChatRow),
      matching: find.text('2'),
    );
    final row = find.ancestor(of: mark, matching: find.byType(ChatRow));
    expect(
      tester
          .getRect(find.descendant(of: row, matching: find.byIcon(pencil)))
          .right,
      lessThan(tester.getRect(mark).left),
    );
    handle.dispose();
  });

  testWidgets('the open channel stays in view when its folder closes', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _Pane(
        order: _inFolder.setFolderOpen('folder 1', open: false),
        selected: '#two',
      ),
    );
    expect(find.text('two'), findsOneWidget);
    expect(find.text('three'), findsNothing);
  });

  testWidgets('dragging a channel onto a closed folder files it there', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _Pane(order: _inFolder.setFolderOpen('folder 1', open: false)),
    );
    await _drag(tester, 'One', 'Work');
    expect(_state(tester).order.folderOf('#one')?.name, 'Work');
  });

  testWidgets('dragging a private chat leaves the channels as they are', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    await _drag(tester, 'ines', 'theo');
    expect(_state(tester).order.nodes.map((node) => node.id), [
      '#one',
      '#two',
      '#three',
      '#four',
      '^call',
      'ines',
      'theo',
    ]);
  });

  testWidgets('messages that arrive during a drag do not move the rows', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('two')),
    );
    await tester.pump(const Duration(milliseconds: 410));
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 200));
    final before = tester.getTopLeft(find.text('three'));
    _state(tester).receive([sampleTarget('#new', topic: 'New'), ..._targets]);
    await tester.pump();
    expect(find.text('new'), findsNothing);
    expect(tester.getTopLeft(find.text('three')), before);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('new'), findsOneWidget);
  });

  testWidgets('Move to folder can create a folder around a channel', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    await tester.longPress(find.text('two'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Later');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_state(tester).order.folderOf('#two')?.name, 'Later');
  });

  testWidgets('Move to folder can take a channel out again', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_Pane(order: _inFolder));
    await tester.longPress(find.text('three'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from folder'));
    await tester.pumpAndSettle();
    expect(_state(tester).order.folderOf('#three'), isNull);
  });

  testWidgets('a folder can be renamed, and deleted without its channels', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_Pane(order: _inFolder));
    final options = find.descendant(
      of: find.byType(FolderRow),
      matching: find.byType(IconButton),
    );
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Play');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_state(tester).order.folders.single.name, 'Play');

    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete folder'));
    await tester.pumpAndSettle();
    expect(_state(tester).order.folders, isEmpty);
    expect(find.text('three'), findsOneWidget);
  });

  testWidgets('a call shows who is in it until the network is lost', (
    tester,
  ) async {
    _phone(tester);
    final call = [sampleTarget('^lounge')];
    await tester.pumpWidget(const _Pane());
    _state(tester).receive(call);
    await tester.pump();
    expect(find.text('theo, kasper, ines, bo'), findsOneWidget);
    await tester.pumpWidget(
      _Pane(key: UniqueKey(), phase: ConnectionPhase.disconnected),
    );
    _state(tester).receive(call);
    await tester.pump();
    expect(find.text('theo, kasper, ines, bo'), findsNothing);
    expect(find.text('Not connected'), findsOneWidget);
  });

  testWidgets('a chat with a display name still shows its real name', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    _state(tester).receive([
      sampleTarget(
        '#real',
        topic: '\x0304,01Red\x03 and \x02bold\x02',
        metadata: {'display-name': 'Staff'},
      ),
    ]);
    await tester.pump();
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('#real · Red and bold'), findsOneWidget);
  });

  testWidgets('pictures come from the builder alone, with the metadata of the '
      'chat', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _Pane(
        pictureBuilder: (context, metadata, fallback) =>
            metadata['avatar'] == null ? fallback : const Text('picture'),
      ),
    );
    _state(tester).receive([
      sampleTarget('#plain'),
      sampleTarget('#drawn', metadata: {'avatar': 'mxc'}),
    ]);
    await tester.pump();
    expect(find.text('picture'), findsOneWidget);
  });

  testWidgets('a folder opened by pausing on it stays open after the drop', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _Pane(order: _inFolder.setFolderOpen('folder 1', open: false)),
    );
    final way =
        tester.getCenter(find.text('Work')) -
        tester.getCenter(find.text('One'));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('One')),
    );
    await tester.pump(const Duration(milliseconds: 410));
    await gesture.moveBy(way);
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('three'), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    final folder = _state(tester).order.folders.single;
    expect(folder.open, isTrue);
    expect(folder.items.first, '#one');
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Undo leaves the user panel free with $scale times the text', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: obbyTheme(Brightness.dark),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: child!,
          ),
          home: const ChannelsDemo(),
        ),
      );
      for (final (from, to) in [('meetups', 'general'), ('D', 'F')]) {
        await _drag(tester, from, to);
        await tester.pump(const Duration(milliseconds: 400));
        final bar = tester.getRect(find.byType(SnackBarAction).last);
        final panel = tester.getRect(find.byType(UserPanel));
        expect(bar.bottom, lessThan(panel.top), reason: from);
        expect(bar.bottom, greaterThan(panel.top - 80), reason: from);
      }
    });
  }

  testWidgets(
    'a second move replaces Undo, and another network takes it away',
    (tester) async {
      _phone(tester);
      await tester.pumpWidget(_Pane(order: _inFolder));
      for (final (from, to) in [('theo', 'ines'), ('four', 'One')]) {
        final way =
            tester.getCenter(find.text(to)) - tester.getCenter(find.text(from));
        final gesture = await tester.startGesture(
          tester.getCenter(find.text(from)),
        );
        await tester.pump(const Duration(milliseconds: 410));
        await gesture.moveBy(way + const Offset(0, 4));
        await tester.pump();
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Undo'), findsOneWidget);
      _state(tester).switchNetwork();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Undo'), findsNothing);
    },
  );

  testWidgets('a sheet left open over another network changes nothing', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_Pane(order: _inFolder));
    for (final action in ['Move down', 'Delete folder', 'Rename folder']) {
      await tester.longPress(find.text('Work'));
      await tester.pumpAndSettle();
      final state = _state(tester);
      final before = state.order;
      state.switchNetwork();
      await tester.pump();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(state.order, same(before), reason: action);
      expect(find.byType(TextField), findsNothing, reason: action);
      expect(tester.takeException(), isNull, reason: action);
    }
  });

  testWidgets('a room with a display name keeps its real name during a call', (
    tester,
  ) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const _Pane());
    _state(tester).receive([
      sampleTarget('^lounge', metadata: {'display-name': 'Staff room'}),
    ]);
    await tester.pump();
    expect(find.text('^lounge · theo, kasper, ines, bo'), findsOneWidget);
    expect(find.semantics.byLabel('Staff room, ^lounge, 4 in call'), findsOne);
    handle.dispose();
  });

  testWidgets('a line reads in the direction of its own text', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    _state(tester).receive([
      sampleTarget('#one', topic: 'قناة (عام)!'),
      sampleTarget('#two', topic: 'Plain text!'),
    ]);
    await tester.pump();
    TextDirection? directionOf(String text) =>
        tester.widget<Text>(find.text(text)).textDirection;
    expect(directionOf('قناة (عام)!'), TextDirection.rtl);
    expect(directionOf('Plain text!'), TextDirection.ltr);
  });

  testWidgets('Private messages can be folded away', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const _Pane());
    await tester.tap(find.text('Private messages'));
    await tester.pump();
    expect(find.text('ines'), findsNothing);
  });

  testWidgets('a screen reader hears a row as one sentence with its actions', (
    tester,
  ) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _Pane(order: _inFolder, muted: const {'#four'}, selected: '#one'),
    );
    final row = find.semantics.byLabel('four, 5 mentions, Muted');
    expect(row, findsOne);
    expect(_actionsOf(row), containsAll(['Move up', 'Move to folder']));
    expect(
      _actionsOf(find.semantics.byLabel('theo, Online')),
      isNot(contains('Move to folder')),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits 320 wide with 200 % text, ${direction.name}', (
      tester,
    ) async {
      _phone(tester, const Size(320, 640));
      await tester.pumpWidget(
        _Pane(
          order: _inFolder,
          selected: '#one',
          textScale: 2,
          direction: direction,
        ),
      );
      await tester.drag(find.text('One'), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.text('Server Notices'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
