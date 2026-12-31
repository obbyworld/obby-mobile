import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/settings/app_folders.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/data/system_notifications.dart';

import '../engine/scripted_server.dart';
import 'saved_app.dart';

/// The whole app with its real engine and a server on a real socket. It needs
/// a [LiveTestWidgetsFlutterBinding], so that the clock runs as on a phone.
extension LiveApp on WidgetTester {
  Future<void> until(bool Function() isRight) async {
    final waited = Stopwatch()..start();
    while (!isRight()) {
      if (waited.elapsed > const Duration(minutes: 1)) {
        final texts = widgetList<Text>(find.byType(Text));
        fail('never came: ${[for (final text in texts) text.data]}');
      }
      await pump(const Duration(milliseconds: 20));
    }
    await pump(const Duration(milliseconds: 50));
  }

  /// Waits for another device, which stands still while we draw no frames.
  Future<T> draw<T>(Future<T> result) async {
    var isDone = false;
    result.whenComplete(() => isDone = true).ignore();
    await until(() => isDone);
    return await result;
  }

  Future<void> untilShown(String text) =>
      until(() => find.text(text).evaluate().isNotEmpty);

  /// Taps the button that says [text], once it is there and holds still.
  Future<void> tapText(String text, {Type? of}) async {
    final buttons = of == null
        ? find.text(text)
        : find.widgetWithText(of, text);
    await until(() => buttons.evaluate().isNotEmpty);
    final button = buttons.last;
    await pump(const Duration(milliseconds: 400));
    await ensureVisible(button);
    await pump(const Duration(milliseconds: 100));
    await tap(button);
    await pump(const Duration(milliseconds: 100));
  }

  Future<ValueStore> open(
    AppFolders folders, {
    Stream<String> links = const Stream.empty(),
    Stream<Shared> shared = const Stream.empty(),
    Stream<NotifiedChat> pressedChats = const Stream.empty(),
    bool hasWindow = true,
  }) async {
    await pumpWidget(
      offlineApp(
        folders,
        links: links,
        shared: shared,
        pressedChats: pressedChats,
        hasWindow: hasWindow,
      ),
    );
    return state<ObbyAppState>(find.byType(ObbyApp)).startup!.values;
  }

  Future<void> leave() async {
    final startup = state<ObbyAppState>(find.byType(ObbyApp)).startup!;
    await until(() => startup.connections != null);
    await pumpWidget(const SizedBox());
    await startup.close();
    await startup.values.file.save();
  }
}

/// A phone where the server 'one' is open, which is the one on [port].
Future<AppFolders> phoneOn(
  int port, {
  List<String> channels = const ['#tea'],
  void Function(ValueStore values)? change,
}) async {
  final folders = newFolders();
  await saveValues(folders, (values) {
    saveServer(values, 'one', port: port, channels: channels);
    values.of(Setting.allowsPlainText, server: 'one').value = true;
    values.of(Setting.openServer).value = 'one';
    change?.call(values);
  });
  return folders;
}

bool hasJoined(ScriptedServer server, String channel) =>
    server.clients.lastOrNull?.heard.any(
      (line) => line.startsWith('JOIN') && line.contains(channel),
    ) ??
    false;

Finder mark(Type row, String count) => find.descendant(
  of: find.descendant(of: find.byType(row), matching: find.byType(Badge)),
  matching: find.text(count),
);
