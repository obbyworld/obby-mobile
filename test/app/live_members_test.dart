import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/features/channels/chat_rows.dart';
import 'package:obby_mobile/features/members/member_list.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/features/members/person_profile.dart';
import 'package:provider/provider.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import 'live_app.dart';

void main() {
  // The navigator takes a held finger away by such an event.
  LiveTestWidgetsFlutterBinding.ensureInitialized()
          .shouldPropagateDevicePointerEvents =
      true;

  setUp(() => FlutterSecureStoragePlatform.instance = LockableKeyStore());

  final bob = find.widgetWithText(MemberRow, 'bob').hitTestable();
  final list = find.byType(MemberList).hitTestable();
  bool isShown(Finder finder) => finder.evaluate().isNotEmpty;

  Future<ScriptedServer> open(WidgetTester tester, Size size) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = await ScriptedServer.start(
      answer: (client, line) {
        if (line == 'MODE #tea b' || line == 'MODE #tea +b') {
          client
            ..say(':irc.test 367 maya #tea bob!*@*')
            ..say(':irc.test 368 maya #tea :End');
          return true;
        }
        if (line != 'WHOIS bob') return false;
        client
          ..say(':irc.test 311 maya bob u h * :Likes tea')
          ..say(':irc.test 318 maya bob :End');
        return true;
      },
    );
    await tester.open(
      await phoneOn(
        server.port,
        channels: ['#tea', '#coffee'],
        change: (values) =>
            values.of(Setting.openChat, server: 'one').value = '#tea',
      ),
    );
    await tester.until(() => hasJoined(server, '#coffee'));
    return server;
  }

  testWidgets('the header of a channel leads to its members', (tester) async {
    await open(tester, const Size(360, 800));
    await tester.until(() => isShown(find.byTooltip('Members').hitTestable()));
    expect(isShown(list), isFalse);
    await tester.tap(find.byTooltip('Members'));
    await tester.until(() => isShown(bob));

    final ignored = tester
        .element(find.byType(MemberList))
        .read<ValueStore>()
        .of(Setting.ignoreList);
    final before = ignored.value;
    await tester.longPress(bob);
    await tester.tapText('Ignore user');
    expect(ignored.value, [...before, 'bob!*@*']);
    await tester.until(() => !isShown(find.byType(BottomSheet)));
    await tester.longPress(bob);
    await tester.tapText('View profile');
    await tester.untilShown('Likes tea');
    await tester.tapText('Unignore user');
    expect(ignored.value, before);

    await tester.until(() => !isShown(find.byType(BottomSheet)));
    await tester.tap(bob);
    await tester.tapText('Open private chat');
    await tester.until(() => !isShown(list));
    expect(find.byTooltip('Members'), findsNothing);
    await tester.leave();
  });

  testWidgets('a wide window shows the members until the reader closes them', (
    tester,
  ) async {
    await open(tester, const Size(1280, 800));
    await tester.until(() => isShown(bob));
    expect(find.byTooltip('Members'), findsNothing);
    await tester.tap(find.widgetWithText(ChatRow, 'coffee'));
    await tester.until(() => isShown(bob));

    await tester.tap(find.byType(CloseButton));
    await tester.until(() => !isShown(list));
    await tester.tap(find.widgetWithText(ChatRow, 'tea'));
    await tester.pump(const Duration(seconds: 1));
    expect(isShown(list), isFalse);

    await tester.tap(find.byTooltip('Members'));
    await tester.until(() => isShown(bob));
    await tester.tap(bob);
    await tester.until(() => isShown(find.byType(PersonProfile)));
    await tester.tap(find.byType(CloseButton));
    await tester.until(() => isShown(bob));
    await tester.leave();
  });

  testWidgets('a profile beside the chat leads back to the members', (
    tester,
  ) async {
    await open(tester, const Size(1000, 800));
    await tester.until(() => isShown(find.byTooltip('Members').hitTestable()));
    await tester.tap(find.byTooltip('Members'));
    await tester.until(() => isShown(bob));
    await tester.tap(bob);
    await tester.until(() => isShown(find.byType(PersonProfile)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byType(BackButton).hitTestable());
    await tester.until(() => isShown(bob));
    await tester.leave();
  });

  testWidgets('offers to kick somebody as soon as we may', (tester) async {
    final server = await open(tester, const Size(1280, 800));
    await tester.until(() => isShown(bob));
    await tester.longPress(bob);
    await tester.untilShown('Ignore user');
    expect(find.text('Kick user'), findsNothing);
    server.clients.single.say(':irc.test MODE #tea +o maya');
    await tester.tapText('Kick user');
    await tester.untilShown('Kick bob from #tea');
    await tester.tap(find.widgetWithText(FilledButton, 'Kick user'));
    await tester.untilShown('The server refused: Unknown command');
    expect(server.clients.single.heard, contains('KICK #tea bob'));
    await tester.leave();
  });

  testWidgets('a turn of the phone keeps what the reader asks for', (
    tester,
  ) async {
    final server = await open(tester, const Size(1280, 800));
    server.clients.single.say(':irc.test MODE #tea +o maya');
    // Our row goes above theirs.
    await tester.untilShown('Op  1');
    await tester.longPress(bob);
    await tester.untilShown('Ban user');
    tester.view.physicalSize = const Size(360, 800);
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapText('Ban user');
    await tester.untilShown('Ban bob from #tea');
    await tester.tap(find.byType(Switch));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(FilledButton, 'Ban user'));
    await tester.untilShown('bob is banned from #tea');
    await tester.leave();
  });
}
