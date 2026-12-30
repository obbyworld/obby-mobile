import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_picker.dart';
import 'package:obby_mobile/ui/emoji/emoji_search.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

List<String> _found(String query, {int? limit}) => [
  for (final emoji in findEmoji(query, limit: limit)) emoji.shortName,
];

void main() {
  group('a search', () {
    test('puts the exact name first, then the start of a name', () {
      expect(_found('smile', limit: 2), ['smile', 'smiley']);
      expect(_found('heart').first, 'heart');
      expect(_found('+1'), ['+1']);
    });

    test('puts the start of a word before the middle of one', () {
      final found = _found('key');
      expect(found.take(2), ['key', 'keyboard']);
      expect(found.indexOf('old_key'), lessThan(found.indexOf('monkey')));
    });

    test('takes spaces and capitals as people type them', () {
      expect(_found('Thumbs up'), ['+1']);
      expect(_found('heart eyes').first, 'heart_eyes');
    });

    test('finds nothing for nothing', () {
      expect(_found(''), isEmpty);
      expect(_found('   '), isEmpty);
    });
  });

  test('the recent ones have each emoji once and come to an end', () {
    final recent = ValueNotifier(const ['🎉', '👍']);
    addTearDown(recent.dispose);
    rememberEmoji(recent, '👍');
    expect(recent.value, ['👍', '🎉']);
    for (final emoji in findEmoji('e')) {
      rememberEmoji(recent, emoji.emoji);
    }
    expect(recent.value, hasLength(24));
  });

  test('a skin tone changes the hands and leaves the rest alone', () {
    final hand = findEmoji('wave').first;
    expect(tinted(hand, 0), '👋');
    expect(tinted(hand, 1), '👋🏻');
    expect(tinted(hand, 5), '👋🏿');
    expect(tinted(findEmoji('handshake').first, 3), '🤝🏽');
    expect(tinted(findEmoji('tada').first, 3), '🎉');
  });

  group('the picker', () {
    late ValueNotifier<List<String>> recent;
    late ValueNotifier<int> tone;
    late List<String?> picked;

    setUp(() {
      recent = ValueNotifier(const []);
      tone = ValueNotifier(0);
      picked = [];
    });

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(360, 800),
      double textScale = 1,
      Set<String> chosen = const {},
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: obbyTheme(Brightness.dark),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked.add(
                await pickEmoji(
                  context,
                  recent: recent,
                  tone: tone,
                  chosen: chosen,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('returns the emoji and remembers it first', (tester) async {
      recent.value = ['🎉', '👍'];
      await open(tester);
      await tester.tap(find.text('👍').first);
      await tester.pumpAndSettle();
      expect(picked, ['👍']);
      expect(recent.value, ['👍', '🎉']);
    });

    testWidgets('shows no recent ones before the first pick', (tester) async {
      await open(tester);
      expect(find.text('Recent'), findsNothing);
      expect(find.text('Smileys'), findsOne);
    });

    testWidgets('closes without an emoji', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(picked, [null]);
      expect(recent.value, isEmpty);
    });

    testWidgets('jumps to a group', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Food and drink'));
      await tester.pumpAndSettle();
      final title = tester.getTopLeft(find.text('Food and drink')).dy;
      final list = tester.getTopLeft(find.byType(ListView).last).dy;
      expect(title - list, inInclusiveRange(0, 40));
    });

    testWidgets('fills the window while the keyboard is open', (tester) async {
      await open(tester);
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.enterText(find.byType(TextField), 'tada');
      await tester.pumpAndSettle();
      expect(find.text('🎉'), findsOne);
      expect(tester.getTopLeft(find.byType(EmojiPicker)).dy, lessThan(100));
      await tester.tap(find.text('🎉'));
      await tester.pumpAndSettle();
      expect(picked, ['🎉']);
    });

    testWidgets('shows the closest match from any place', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Objects'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'e');
      await tester.pump();
      expect(find.text(findEmoji('e').first.emoji), findsOne);
    });

    testWidgets('says when nothing fits', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'qqqq');
      await tester.pump();
      expect(find.text('No results. Try fewer letters'), findsOne);
    });

    testWidgets('shows people in the tone of the reader', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Change skin tone'));
      await tester.enterText(find.byType(TextField), 'wave');
      await tester.pump();
      expect(tone.value, 1);
      expect(find.text('👋🏻'), findsOne);
    });

    testWidgets('names each emoji and marks the chosen ones', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, chosen: {'😀'});
      expect(
        tester.getSemantics(find.bySemanticsLabel('grinning face')),
        isSemantics(isSelected: true, isButton: true),
      );
      semantics.dispose();
    });

    for (final (size, scale) in [
      (const Size(320, 640), 2.0),
      (const Size(800, 360), 1.0),
      (const Size(1180, 820), 1.0),
    ]) {
      testWidgets('fits $size at $scale, with room for a finger', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        recent.value = ['👍'];
        await open(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        semantics.dispose();
      });
    }
  });
}
