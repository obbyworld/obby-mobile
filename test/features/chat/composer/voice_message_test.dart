import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/chat_state.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/features/chat/composer/voice_message.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../../tool/demo/fake_players.dart';
import '../../../../tool/demo/fake_recorder.dart';
import 'composer_fixture.dart';

const _host = ['https://files.example.test/put'];

void main() {
  late FakeRecorder microphone;
  late List<Object?> screenIsKeptOn;
  late bool asksAgain;
  late int openedSettings;

  setUp(() {
    RecordPlatform.instance = microphone = FakeRecorder();
    screenIsKeptOn = [];
    asksAgain = false;
    openedSettings = 0;
  });

  Future<ComposerFixture> start(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('world.obby.mobile/call'),
      (call) async {
        switch (call.method) {
          case 'keepScreenOn':
            screenIsKeptOn.add(call.arguments);
          case 'asksForMicrophone':
            return asksAgain;
          case 'openSettings':
            openedSettings++;
        }
        return null;
      },
    );
    final it = await ComposerFixture.start(tester);
    await it.know(fileHosts: _host);
    await it.show();
    return it;
  }

  final record = find.byTooltip('Record voice message');
  final stop = find.byTooltip('Stop recording');

  /// The microphone hears something for so long.
  Future<void> hear(
    WidgetTester tester,
    ComposerFixture it, [
    Duration time = const Duration(seconds: 3),
  ]) async {
    await it.hearFromEngine();
    microphone.hear();
    await it.hearFromEngine();
    await tester.pump(time);
    await tester.pump();
  }

  Draft draftOf(ComposerFixture it) => it.drafts.read(server, '#garden');

  Future<void> expectPreview(WidgetTester tester, ComposerFixture it) async {
    await it.finishAttaching();
    while (draftOf(it).attachments.isEmpty) {
      await it.hearFromEngine();
    }
    await tester.pump();
    expect(find.text('Voice message'), findsOne);
    expect(record, findsNothing);
    expect(microphone.isOn, isFalse);
    expect(microphone.alive, 0);
    final attachment = draftOf(it).attachments.single;
    expect(
      attachment.split('/').last,
      matches(RegExp(r'^voice-message-\d{4}-\d\d-\d\d-\d{6}\.aac$')),
    );
    expect(it.drafts.isClean(attachment), isTrue);
    expect(it.drafts.fileOf(attachment).readAsBytesSync(), FakeRecorder.frame);
    expect(screenIsKeptOn.toSet().toList(), [true, false]);
    expect(screenIsKeptOn.last, isFalse);
    expect(it.session.outbox.to('#garden'), isEmpty);
  }

  testWidgets('a tap starts it, and another one ends it in the draft', (
    tester,
  ) async {
    final it = await start(tester);
    await tester.tap(record);
    await it.hearFromEngine();
    expect(it.sounds, 1);
    expect(microphone.config.encoder, AudioEncoder.aacLc);
    expect(microphone.config.numChannels, 1);
    expect(microphone.config.bitRate, 64000);
    await hear(tester, it, const Duration(seconds: 12));
    expect(find.text('0:12'), findsOne);
    expect(find.byTooltip('Attach').hitTestable(), findsNothing);
    await tester.tap(stop);
    await expectPreview(tester, it);
    await tester.tap(it.sendButton);
    await tester.pump();
    expect(it.session.outbox.to('#garden'), hasLength(1));
    await it.finishUploads();
  });

  testWidgets('it lasts as long as the finger', (tester) async {
    final it = await start(tester);
    final finger = await tester.startGesture(tester.getCenter(record));
    await tester.pump(const Duration(milliseconds: 600));
    await hear(tester, it);
    expect(microphone.isOn, isTrue);
    await finger.up();
    await expectPreview(tester, it);
  });

  testWidgets('it ends when the system takes the touch', (tester) async {
    final it = await start(tester);
    final finger = await tester.startGesture(tester.getCenter(record));
    await tester.pump(const Duration(milliseconds: 600));
    await hear(tester, it);
    await finger.cancel();
    await expectPreview(tester, it);
  });

  testWidgets('two starts at once are one recording', (tester) async {
    final it = await start(tester);
    final isReady = Completer<void>();
    microphone.readiness = isReady.future;
    await tester.tap(record);
    await it.hearFromEngine();
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.tap(record);
    await it.hearFromEngine();
    isReady.complete();
    await it.hearFromEngine();
    expect(microphone.started, 1);
    await hear(tester, it);
    await tester.tap(stop);
    await expectPreview(tester, it);
  });

  testWidgets('a start that comes too late records nothing', (tester) async {
    final it = await start(tester);
    final isReady = Completer<void>();
    microphone.readiness = isReady.future;
    await tester.tap(record);
    await it.hearFromEngine();
    await it.leave();
    isReady.complete();
    await it.hearFromEngine();
    expect(microphone.started, 1);
    expect(microphone.isOn, isFalse);
    expect(microphone.alive, 0);
    expect(screenIsKeptOn, isEmpty);
    expect(draftOf(it).isEmpty, isTrue);
  });

  testWidgets('it goes on when the finger moves up', (tester) async {
    final it = await start(tester);
    final finger = await tester.startGesture(tester.getCenter(record));
    await tester.pump(const Duration(milliseconds: 600));
    await hear(tester, it);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOne);
    await finger.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    await finger.up();
    await hear(tester, it, Duration.zero);
    expect(microphone.isOn, isTrue);
    await tester.tap(find.byTooltip('Discard'));
    await it.hearFromEngine();
    expect(microphone.isOn, isFalse);
    expect(microphone.alive, 0);
    expect(record, findsOne);
    expect(draftOf(it).isEmpty, isTrue);
  });

  testWidgets('a short touch counts as a tap', (tester) async {
    final it = await start(tester);
    final finger = await tester.startGesture(tester.getCenter(record));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.up();
    await it.hearFromEngine();
    expect(microphone.isOn, isTrue);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    await tester.tap(find.byTooltip('Discard'));
    await it.hearFromEngine();
  });

  for (final (what, end)
      in <(String, void Function(WidgetTester, ComposerFixture))>[
        (
          'the app is hidden',
          (tester, _) {
            const [
              AppLifecycleState.inactive,
              AppLifecycleState.hidden,
            ].forEach(tester.binding.handleAppLifecycleStateChanged);
          },
        ),
        ('the phone rings', (_, _) => microphone.interrupt()),
        ('the microphone fails', (_, _) => microphone.fail()),
        ('a call starts', (_, it) => it.calls.join(it.session, '#garden')),
      ]) {
    testWidgets('it is a draft when $what', (tester) async {
      final it = await start(tester);
      addTearDown(it.calls.leave);
      await tester.tap(record);
      await it.hearFromEngine();
      await hear(tester, it);
      end(tester, it);
      while (draftOf(it).attachments.isEmpty) {
        await it.hearFromEngine();
      }
      if (tester.binding.lifecycleState == .hidden) {
        const [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ].forEach(tester.binding.handleAppLifecycleStateChanged);
      }
      await expectPreview(tester, it);
    });
  }

  testWidgets('it waits until the disk has room for it', (tester) async {
    final it = await start(tester);
    await tester.tap(record);
    await it.hearFromEngine();
    await hear(tester, it);
    IOOverrides.global = FullDisk();
    addTearDown(() => IOOverrides.global = null);
    await tester.tap(stop);
    while (find.byTooltip('Try again').evaluate().isEmpty) {
      await it.hearFromEngine();
    }
    expect(find.text('Free up space on this device, then try again'), findsOne);
    expect(find.text('0:03'), findsOne);
    expect(microphone.isOn, isFalse);
    expect(microphone.alive, 0);
    expect(draftOf(it).isEmpty, isTrue);
    IOOverrides.global = null;
    await tester.tap(find.byTooltip('Try again'));
    await expectPreview(tester, it);
    expect(find.textContaining('Free up space'), findsNothing);
  });

  testWidgets('it can be discarded while the disk has no room for it', (
    tester,
  ) async {
    final it = await start(tester);
    await tester.tap(record);
    await it.hearFromEngine();
    await hear(tester, it);
    IOOverrides.global = FullDisk();
    addTearDown(() => IOOverrides.global = null);
    await tester.tap(stop);
    while (find.byTooltip('Try again').evaluate().isEmpty) {
      await it.hearFromEngine();
    }
    await tester.tap(find.byTooltip('Discard'));
    await it.hearFromEngine();
    expect(record, findsOne);
    expect(microphone.alive, 0);
  });

  for (final encryption in const [
    EncryptionStateKeyChanged(),
    EncryptionStateNegotiating(),
    EncryptionStateEstablished(verified: false, peerClosed: false),
  ]) {
    testWidgets('it is a draft when the chat gets ${encryption.runtimeType}', (
      tester,
    ) async {
      final it = await start(tester);
      await it.show(chat: 'bob');
      Future<void> become(EncryptionState encryption) => it.know(
        fileHosts: _host,
        targets: [targetOf('bob', encryption: encryption)],
      );
      await tester.tap(record);
      await it.hearFromEngine();
      await hear(tester, it);
      await become(const EncryptionStateOfferReceived());
      expect(microphone.isOn, isTrue);
      await become(encryption);
      Draft draft() => it.drafts.read(server, 'bob');
      while (draft().attachments.isEmpty) {
        await it.hearFromEngine();
      }
      expect(microphone.isOn, isFalse);
      expect(microphone.alive, 0);
      expect(
        it.drafts.fileOf(draft().attachments.single).readAsBytesSync(),
        FakeRecorder.frame,
      );
      expect(it.sent, isEmpty);
      expect(it.session.outbox.to('bob'), isEmpty);
    });
  }

  testWidgets('it is a draft when the reader leaves the chat', (tester) async {
    final it = await start(tester);
    await tester.tap(record);
    await it.hearFromEngine();
    await hear(tester, it);
    await it.leave();
    await it.hearFromEngine();
    await it.show();
    await expectPreview(tester, it);
  });

  testWidgets('it ends at the longest length, and says so', (tester) async {
    final it = await start(tester);
    await tester.tap(record);
    await it.hearFromEngine();
    await hear(tester, it, VoiceMessage.longest);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('It reached the longest length'), findsOne);
    await expectPreview(tester, it);
  });

  testWidgets('nothing starts without the microphone, and it says why', (
    tester,
  ) async {
    final it = await start(tester);
    final settings = find.text('Open settings');
    microphone.isAllowed = false;
    for (asksAgain in [true, false]) {
      await tester.tap(record);
      await it.hearFromEngine();
      expect(find.text('Allow microphone access to record sound'), findsOne);
      expect(settings, asksAgain ? findsNothing : findsOne);
    }
    await tester.tap(settings);
    expect(openedSettings, 1);
    microphone
      ..isAllowed = true
      ..hasMicrophone = false;
    await tester.tap(record);
    await it.hearFromEngine();
    expect(find.text('Try recording again'), findsOne);
    expect(settings, findsNothing);
    expect(microphone.alive, 0);
    expect(draftOf(it).isEmpty, isTrue);
  });

  testWidgets('a screen reader hears what the buttons do', (tester) async {
    final it = await start(tester);
    void expectButton(Finder button, String name) => expect(
      tester.getSemantics(button),
      isSemantics(tooltip: name, isButton: true, hasTapAction: true),
    );
    expectButton(record, 'Record voice message');
    await tester.tap(record);
    await it.hearFromEngine();
    expectButton(stop, 'Stop recording');
    await tester.tap(find.byTooltip('Discard'));
    await it.hearFromEngine();
    await it.focus();
    await it.keyboardSays('hi');
    expectButton(it.sendButton, 'Send message');
  });

  testWidgets('it is offered in an empty field of a chat that takes files', (
    tester,
  ) async {
    final it = await start(tester);
    expect(record, findsOne);
    await it.focus();
    await it.keyboardSays('hi');
    expect(record, findsNothing);
    await it.keyboardSays('');
    expect(record, findsOne);
    it.calls.join(it.session, '#garden');
    addTearDown(it.calls.leave);
    await tester.pump();
    expect(record, findsNothing);
    it.calls.leave();
    await tester.pump();
    expect(record, findsOne);
    await it.show(chat: 'bob');
    expect(record, findsOne);
    for (final (encryption, isOffered) in const [
      (EncryptionStateNegotiating(), findsNothing),
      (
        EncryptionStateEstablished(verified: false, peerClosed: false),
        findsOne,
      ),
      (
        EncryptionStateEstablished(verified: false, peerClosed: true),
        findsNothing,
      ),
    ]) {
      await it.know(
        fileHosts: _host,
        targets: [targetOf('bob', encryption: encryption)],
      );
      await tester.pump();
      expect(record, isOffered);
    }
  });

  testWidgets('a call keeps its microphone and its camera', (tester) async {
    final it = await start(tester);
    it.calls.join(it.session, '#garden');
    addTearDown(it.calls.leave);
    Future<List<bool>> offered() async {
      await tester.tap(find.byTooltip('Attach'));
      await tester.pumpAndSettle();
      final found = [
        for (final source in ['Take photo', 'Record video', 'Choose file'])
          find.text(source).evaluate().isNotEmpty,
      ];
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      return found;
    }

    expect(await offered(), [true, false, true]);
    it.calls.running!.picture.wish = .camera;
    expect(await offered(), [false, false, true]);
    it.calls.leave();
    expect(await offered(), [true, true, true]);
  });

  testWidgets('the keyboard stays and types nothing', (tester) async {
    final it = await start(tester);
    await it.focus();
    await tester.tap(record);
    await it.hearFromEngine();
    expect(tester.testTextInput.isVisible, isTrue);
    await it.keyboardSays('typed');
    expect(it.text, isEmpty);
    await tester.tap(find.byTooltip('Discard'));
    await it.hearFromEngine();
    await it.keyboardSays('typed');
    expect(it.text, 'typed');
  });

  testWidgets('the reader hears it before it goes out', (tester) async {
    final players = FakePlayers();
    VideoPlayerPlatform.instance = players;
    final it = await start(tester);
    await it.attach({'voice-message-1.aac': FakeRecorder.frame});
    final play = find.byTooltip('Play');
    await tester.tap(play);
    await it.hearFromEngine();
    expect(it.sounds, 1);
    expect(players.isPlaying, isTrue);
    expect(players.opened.single.isScheme('file'), isTrue);
    players.position = const Duration(seconds: 7);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('0:07'), findsOne);
    players.end();
    await it.hearFromEngine();
    expect(play, findsOne);
    expect(players.alive, 0);
    expect(find.text('Voice message'), findsOne);

    await tester.tap(play);
    await it.hearFromEngine();
    it.calls.join(it.session, '#garden');
    addTearDown(it.calls.leave);
    await it.hearFromEngine();
    expect(players.alive, 0);
  });

  testWidgets('a sound that breaks is not offered again', (tester) async {
    final players = FakePlayers();
    VideoPlayerPlatform.instance = players;
    final it = await start(tester);
    await it.attach({'voice-message-1.aac': FakeRecorder.frame});
    await tester.tap(find.byTooltip('Play'));
    await it.hearFromEngine();
    players.fail();
    await it.hearFromEngine();
    expect(players.alive, 0);
    expect(find.byTooltip('Play'), findsNothing);
    expect(find.text('Voice message'), findsOne);
  });

  testWidgets('a draft of its own keeps the setting of the disk', (
    tester,
  ) async {
    final it = await start(tester);
    it.isKept = false;
    await tester.tap(record);
    await it.hearFromEngine();
    await hear(tester, it);
    await tester.tap(stop);
    await expectPreview(tester, it);
    expect(
      it.values.of(Setting.draft, server: server, chat: '#garden').value,
      const Draft(),
    );
  });
}
