@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/channels.dart';

Future<void> _loadFont(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.syncValue(ByteData.sublistView(bytes)));
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _loadFont('Recursive', 'assets/fonts/Recursive.ttf');
    final flutter = Platform.environment['FLUTTER_ROOT']!;
    await _loadFont(
      'MaterialIcons',
      '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    ChannelsDemo demo = const ChannelsDemo(),
  }) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = size * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: obbyTheme(brightness),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: demo,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> compare(WidgetTester tester, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  for (final brightness in Brightness.values) {
    testWidgets('phone, ${brightness.name}', (tester) async {
      await pump(tester, brightness: brightness);
      await compare(tester, 'phone_${brightness.name}');
    });

    testWidgets('tablet, ${brightness.name}', (tester) async {
      await pump(
        tester,
        size: const Size(1024, 768),
        brightness: brightness,
        demo: const ChannelsDemo(selectedServer: 'libera'),
      );
      await compare(tester, 'tablet_${brightness.name}');
    });

    testWidgets('dragging, ${brightness.name}', (tester) async {
      await pump(tester, brightness: brightness);
      final start = tester.getCenter(find.text('meetups'));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 420));
      await gesture.moveTo(
        tester.getCenter(find.text('web')) + const Offset(24, 22),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await compare(tester, 'dragging_${brightness.name}');
      await gesture.moveTo(
        tester.getCenter(find.text('Hangout')) + const Offset(16, 4),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await compare(tester, 'dragging_into_folder_${brightness.name}');
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await compare(tester, 'moved_${brightness.name}');
    });
  }

  testWidgets('phone with 200 % text', (tester) async {
    await pump(tester, size: const Size(320, 844), textScale: 2);
    await compare(tester, 'phone_large_text');
  });

  testWidgets('long names', (tester) async {
    await pump(
      tester,
      size: const Size(320, 700),
      demo: const ChannelsDemo(
        longNames: true,
        selectedChat: '#averyveryverylongchannelnamewithoutanybreaks',
      ),
    );
    await compare(tester, 'phone_long_names');
  });

  testWidgets('right to left', (tester) async {
    await pump(tester, direction: TextDirection.rtl);
    await compare(tester, 'phone_rtl');
  });

  testWidgets('disconnected', (tester) async {
    await pump(
      tester,
      demo: const ChannelsDemo(phase: ConnectionPhase.disconnected),
    );
    await compare(tester, 'phone_disconnected');
  });

  testWidgets('actions', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('design'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await compare(tester, 'phone_actions');
  });
}
