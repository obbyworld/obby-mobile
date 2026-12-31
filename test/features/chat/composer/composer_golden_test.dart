@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/features/chat/outgoing_strip.dart';
import 'package:record_platform_interface/record_platform_interface.dart';

import '../../../../tool/demo/fake_recorder.dart';
import 'composer_fixture.dart';

const _host = ['https://files.example.test/put'];
const _small = Size(360, 800);
const _side = Size(800, 360);
const _tablet = Size(1180, 820);

/// Enough of a chat to see what lies over it.
final _messages = ListView(
  reverse: true,
  padding: const EdgeInsets.all(16),
  children: [
    for (var i = 0; i < 30; i++)
      const Text('The beans are up, the squash still sleeps.\n'),
  ],
);

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Recursive', 'assets/fonts/Recursive.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  Future<ComposerFixture> start(WidgetTester tester) async {
    final it = await ComposerFixture.start(tester);
    it.members = [
      memberOf('alfredo_from_the_very_long_nick_club'),
      memberOf('alice', displayName: 'Alice Lindqvist'),
      memberOf('bob', displayName: 'Uncle Alan'),
      memberOf('the_al'),
    ];
    await it.know(commands: ['LIST', 'MODE', 'TOPIC']);
    return it;
  }

  Future<void> compare(WidgetTester tester, String name) async {
    // The field scrolls to the caret one frame later.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('phone, ${brightness.name}', (tester) async {
      final it = await start(tester);
      await it.show(
        size: _small,
        brightness: brightness,
        keyboard: 300,
        messages: _messages,
      );
      await compare(tester, 'phone_empty_${brightness.name}');
      it.answering.value = messageOf(
        'bob',
        'Did you water the tomatoes behind the shed this morning, or not yet?',
      );
      await tester.pump();
      await it.keyboardSays(
        'Yes, at eight.\nThe ones in the back got more, since they were dry',
      );
      await compare(tester, 'phone_reply_${brightness.name}');
      it.answering.value = null;
      await it.keyboardSays('@al');
      await it.hearFromEngine();
      await tester.sendKeyEvent(.arrowUp);
      await compare(tester, 'phone_nicks_${brightness.name}');
    });

    testWidgets('tablet, ${brightness.name}', (tester) async {
      final it = await start(tester);
      await it.show(size: _tablet, brightness: brightness, messages: _messages);
      await it.focus();
      await it.keyboardSays('/');
      await compare(tester, 'tablet_commands_${brightness.name}');
    });

    testWidgets('formats, ${brightness.name}', (tester) async {
      final it = await start(tester);
      await it.show(size: _small, brightness: brightness, messages: _messages);
      await it.focus();
      it.drafts.write(
        server,
        'bob',
        const Draft(
          text:
              'Pick the \x02ripe\x0f ones, \x1enot\x0f the '
              '\x0303green\x0f or \x0302blue\x0f, see \x11/bed 4\x0f',
        ),
        isKept: false,
      );
      await it.show(
        chat: 'bob',
        size: _small,
        brightness: brightness,
        messages: _messages,
      );
      await compare(tester, 'phone_formatted_${brightness.name}');
      await tester.longPressAt(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(90, 10),
      );
      await compare(tester, 'phone_selection_${brightness.name}');
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Format'));
      await tester.pumpAndSettle();
      await compare(tester, 'phone_formats_${brightness.name}');
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('bot command, ${brightness.name}', (tester) async {
      final it = await start(tester);
      it.members = [memberOf('dice')];
      await it.know(
        bots: const [
          Bot(
            nick: 'dice',
            network: false,
            fromConfig: false,
            commands: [
              BotCommand(
                name: 'roll',
                description: 'Roll some dice for the whole channel',
                public: true,
                private: true,
                pm: false,
                options: [
                  BotOption(
                    name: 'sides',
                    description: 'How many sides each one has',
                    kind: .integer,
                    required: true,
                    choices: [],
                  ),
                  BotOption(
                    name: 'kind',
                    kind: .text,
                    required: false,
                    choices: ['fair', 'loaded', 'exploding'],
                  ),
                  BotOption(
                    name: 'note',
                    kind: .text,
                    required: false,
                    choices: [],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      await it.show(
        size: _small,
        brightness: brightness,
        keyboard: 300,
        messages: _messages,
      );
      await it.focus();
      await it.keyboardSays('/');
      await it.hearFromEngine();
      await it.keyboardSays('/roll ');
      await tester.pump();
      await tester.tap(it.sendButton);
      await compare(tester, 'phone_bot_${brightness.name}');
      await tester.enterText(find.byType(EditableText).first, '20');
      await tester.tap(find.byType(EditableText).at(1));
      await compare(tester, 'phone_bot_choices_${brightness.name}');
    });
  }

  testWidgets('phone with what was sent before', (tester) async {
    final it = await start(tester);
    await it.show(size: _small, keyboard: 300, messages: _messages);
    await it.focus();
    for (final text in [
      'The squash still sleeps.\nThe beans do not.',
      '/topic #garden :The season has started',
      'Pick the ripe ones first',
    ]) {
      await it.keyboardSays(text);
      await tester.tap(it.sendButton);
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Write a sent message again'));
    await compare(tester, 'phone_sent_before');
  });

  testWidgets('phone on its side with the keyboard open', (tester) async {
    final it = await start(tester);
    await it.show(size: _side, keyboard: 180, messages: _messages);
    await it.focus();
    await it.keyboardSays('one\ntwo\nthree\nfour\nfive\nsix');
    await compare(tester, 'side_lines');
    await it.keyboardSays('/');
    await compare(tester, 'side_commands');
  });

  testWidgets('200 % text on a narrow phone', (tester) async {
    final it = await start(tester);
    await it.show(
      size: const Size(320, 640),
      textScale: 2,
      keyboard: 240,
      messages: _messages,
    );
    it.answering.value = messageOf('bob', 'Did you water the tomatoes?');
    await tester.pump();
    await it.keyboardSays('@al');
    await it.hearFromEngine();
    await compare(tester, 'large_text_nicks');
  });

  testWidgets('right to left, with a command that came back', (tester) async {
    final it = await start(tester);
    await it.show(
      chat: 'bob',
      size: _small,
      direction: .rtl,
      messages: _messages,
    );
    await it.focus();
    await it.keyboardSays('/msg carol hello');
    await tester.tap(it.sendButton);
    await tester.pump();
    await it.tell(
      ObbyEventSendFailed(
        id: it.sent.single.id,
        reason: const SendFailureWithheld(reason: .notReady),
      ),
    );
    await compare(tester, 'rtl_refused');
  });

  for (final keyboard in <double>[0, 180]) {
    testWidgets('a reply on its side, keyboard: $keyboard', (tester) async {
      final it = await start(tester);
      await it.show(
        size: const Size(800, 304),
        keyboard: keyboard,
        messages: _messages,
      );
      it.answering.value = messageOf('bob', 'Did you water the tomatoes?');
      await tester.pump();
      await it.keyboardSays('Yes, at eight.');
      await compare(tester, 'side_reply_${keyboard.toInt()}');
    });
  }

  testWidgets('a whisper to a message that is gone', (tester) async {
    final it = await start(tester);
    it.drafts.write(
      server,
      '#garden',
      const Draft(
        text: 'Only for you',
        answered: (msgid: null, readers: 'bob', isWhisper: true),
      ),
      isKept: false,
    );
    await it.show(size: _small, messages: _messages);
    await compare(tester, 'phone_whisper_lost');
  });

  testWidgets('disconnected', (tester) async {
    final it = await start(tester);
    await it.know(phase: .disconnected);
    await it.show(size: _small, messages: _messages);
    await compare(tester, 'phone_disconnected');
  });

  Future<ComposerFixture> startWithFiles(WidgetTester tester) async {
    final it = await start(tester);
    await it.know(fileHosts: _host);
    return it;
  }

  Future<void> addFiles(WidgetTester tester, ComposerFixture it) async {
    const samples = 'test/data/media/samples';
    await it.attach({
      'photo-2026-01-02-101500.jpg': File('$samples/photo.jpg')
          .readAsBytesSync(),
      'seeds.txt': utf8.encode('beans'),
      'film.mp4': File('$samples/film.mp4').readAsBytesSync(),
    });
    await tester.runAsync(
      () => Future.wait([
        for (final image in find.byType(Image).evaluate())
          precacheImage((image.widget as Image).image, image),
      ]),
    );
    await tester.pump();
  }

  for (final brightness in Brightness.values) {
    testWidgets('files on a phone, ${brightness.name}', (tester) async {
      final it = await startWithFiles(tester);
      await it.show(size: _small, brightness: brightness, messages: _messages);
      await it.focus();
      await it.keyboardSays('What the garden looks like');
      await addFiles(tester, it);
      await compare(tester, 'phone_files_${brightness.name}');
    });
  }

  testWidgets('files on a phone on its side', (tester) async {
    final it = await startWithFiles(tester);
    await it.show(size: _side, keyboard: 200, messages: _messages);
    await addFiles(tester, it);
    await compare(tester, 'phone_files_side');
  });

  testWidgets('files that came back, 200 % text, right to left', (
    tester,
  ) async {
    final it = await startWithFiles(tester);
    await it.show(
      size: const Size(320, 640),
      textScale: 2,
      direction: TextDirection.rtl,
      brightness: Brightness.light,
      messages: _messages,
    );
    await addFiles(tester, it);
    await tester.tap(it.sendButton);
    await it.finishUploads();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await compare(tester, 'phone_files_large_text_rtl');
  });

  for (final (name, size, brightness, textScale, direction) in const [
    ('phone_dark', _small, Brightness.dark, 1.0, TextDirection.ltr),
    ('phone_light', _small, Brightness.light, 1.0, TextDirection.ltr),
    ('side', _side, Brightness.dark, 1.0, TextDirection.ltr),
    ('tablet', _tablet, Brightness.light, 1.0, TextDirection.ltr),
    ('large_text_rtl', Size(320, 640), Brightness.dark, 2.0, TextDirection.rtl),
  ]) {
    testWidgets('files on their way, and more of them, $name', (tester) async {
      final it = await start(tester);
      // The files wait for a token that never comes.
      await it.know(tokenHost: _host.single, account: 'ada');
      final outbox = it.session.outbox;
      await it.show(
        size: size,
        brightness: brightness,
        textScale: textScale,
        direction: direction,
        messages: Column(
          children: [
            OutgoingStrip(outbox, '#garden'),
            Expanded(child: _messages),
          ],
        ),
      );
      await it.attach({'seeds.txt': utf8.encode('beans')});
      await tester.tap(it.sendButton);
      await tester.pump();
      await addFiles(tester, it);
      await tester.tap(it.sendButton);
      await tester.pump();
      for (final message in outbox.to('#garden')) {
        (message.progress as ValueNotifier).value = 0.4;
      }
      await compare(tester, 'outgoing_$name');

      await tester.tap(find.byTooltip('Attach'));
      await tester.pumpAndSettle();
      await compare(tester, 'attach_$name');
      Navigator.of(tester.element(find.text('Take photo'))).pop();
      await tester.pumpAndSettle();
      outbox.to('#garden').forEach(outbox.cancel);
      await it.finishUploads();
      // The question for the token gives up.
      await tester.pump(const Duration(seconds: 10));
    });
  }

  for (final (name, size, brightness, textScale, direction) in const [
    ('phone_dark', _small, Brightness.dark, 1.0, TextDirection.ltr),
    ('phone_light', _small, Brightness.light, 1.0, TextDirection.ltr),
    ('side', _side, Brightness.light, 1.0, TextDirection.ltr),
    ('tablet', _tablet, Brightness.dark, 1.0, TextDirection.ltr),
    ('large_text_rtl', Size(320, 640), Brightness.dark, 2.0, TextDirection.rtl),
  ]) {
    testWidgets('a voice message, $name', (tester) async {
      final microphone = RecordPlatform.instance = FakeRecorder();
      final it = await start(tester);
      await it.know(fileHosts: _host);
      await it.show(
        size: size,
        brightness: brightness,
        textScale: textScale,
        direction: direction,
        messages: _messages,
      );
      await compare(tester, 'voice_offered_$name');
      final finger = await tester.startGesture(
        tester.getCenter(find.byTooltip('Record voice message')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      microphone.hear();
      await it.hearFromEngine();
      for (var i = 0; i < 70; i++) {
        microphone.loudness = -26 + 22 * sin(i / 3) * cos(i / 7);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await compare(tester, 'voice_held_$name');
      await finger.moveBy(const Offset(0, -80));
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      await compare(tester, 'voice_locked_$name');
      IOOverrides.global = FullDisk();
      addTearDown(() => IOOverrides.global = null);
      await tester.tap(find.byTooltip('Stop recording'));
      while (find.byTooltip('Try again').evaluate().isEmpty) {
        await it.hearFromEngine();
      }
      IOOverrides.global = null;
      await compare(tester, 'voice_unsaved_$name');
      await tester.tap(find.byTooltip('Try again'));
      while (it.drafts.read(server, '#garden').attachments.isEmpty) {
        await it.hearFromEngine();
      }
      await it.finishAttaching();
      await compare(tester, 'voice_preview_$name');
    });
  }
}
