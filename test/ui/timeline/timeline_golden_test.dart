@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_scrubber.dart';

import '../../../tool/demo/timeline_demo.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Recursive',
    )..addFont(rootBundle.load('assets/fonts/Recursive.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  const devices = {'phone': Size(390, 844), 'tablet': Size(1024, 768)};
  for (final MapEntry(key: device, value: size) in devices.entries) {
    for (final brightness in Brightness.values) {
      Future<DemoHost> open(
        WidgetTester tester, {
        TimelinePosition position = const TimelinePosition.latest(),
        int? unread,
        Locale locale = const Locale('en'),
      }) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final host = DemoHost(now: DateTime(2026, 6, 14, 18), count: 6000);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: obbyTheme(brightness),
            locale: locale,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(
              body: DemoChat(
                host: host,
                controller: TimelineController(position: position),
                unreadId: unread,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        return host;
      }

      Future<void> compare(String name) => expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_${device}_${brightness.name}.png'),
      );

      testWidgets('the bottom, $device, ${brightness.name}', (tester) async {
        await open(tester, unread: 5994);
        await compare('bottom');
      });

      testWidgets('the scrubber, $device, ${brightness.name}', (tester) async {
        await open(tester);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final thumb = find.byKey(TimelineScrubber.thumbKey);
        final finger = await tester.startGesture(tester.getCenter(thumb));
        await finger.moveBy(const Offset(0, -10));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await compare('scrubber');
        await finger.moveBy(const Offset(0, -300));
        await tester.pump();
        await compare('placeholders');
        await finger.up();
        await tester.pumpAndSettle(const Duration(seconds: 1));
      });
    }
  }
}
