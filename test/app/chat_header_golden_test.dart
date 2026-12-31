@Tags(['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/shell/chat_header.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/panes/pane_controller.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../tool/demo/channels.dart';

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  const topic = 'Release on Friday · notes at https://example.com/notes';
  for (final (look, width, scale, brightness, direction) in [
    ('header', 360.0, 1.0, Brightness.dark, TextDirection.ltr),
    ('header_light', 360.0, 1.0, Brightness.light, TextDirection.ltr),
    ('header_large_text', 320.0, 2.0, Brightness.dark, TextDirection.ltr),
    ('header_right_to_left', 360.0, 1.0, Brightness.dark, TextDirection.rtl),
  ]) {
    testWidgets(look, (tester) async {
      tester.view
        ..physicalSize = Size(width, scale == 1 ? 576 : 700)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final panes = PaneController(vsync: tester);
      addTearDown(panes.dispose);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(brightness),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: PaneScope(
                controller: panes,
                listDocked: false,
                sideDocked: false,
                child: Column(
                  children: [
                    for (final target in [
                      sampleTarget('#general', topic: topic),
                      sampleTarget('#general', topic: topic, typing: ['iris']),
                      sampleTarget(
                        '#a-channel-with-a-rather-long-name',
                        typing: ['iris', 'theo', 'mila', 'jonas', 'bo'],
                      ),
                      sampleTarget('#quiet', memberCount: 12),
                      sampleTarget('iris', online: true),
                      sampleTarget('theo'),
                      sampleTarget('#off', topic: topic),
                      sampleTarget('^talk', topic: topic),
                    ])
                      ChatHeader(
                        target: target,
                        id: target.name,
                        phase: target.name == '#off'
                            ? ConnectionPhase.disconnected
                            : ConnectionPhase.registered,
                        onTap: () {},
                        onCall: target.name == '^talk' ? () {} : null,
                      ),
                    const ChatHeader.titled(
                      'Server Notices',
                      icon: Icons.dns_outlined,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$look.png'),
      );
    });
  }
}
