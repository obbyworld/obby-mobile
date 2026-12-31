import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Notified = ({
  String? channel,
  String network,
  String hidden,
  List<String> says,
  String? note,
  String about,
  bool canAnswer,
});

/// The notifications of a phone.
final class NotificationShade {
  new(this._tester, {this.allows = true}) {
    const channel = MethodChannel('world.obby.mobile/notifications');
    final messenger = _tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  final WidgetTester _tester;
  bool allows;

  /// The phone tells only after this whether it allows them.
  Future<void> isAsked = Future.value();

  /// How long the phone takes to say what is on the screen.
  Duration listsAfter = Duration.zero;

  /// What the reader calls other apps, by their packages.
  Map<String, String> names = const {};

  /// What is on the screen, by its tag.
  final Map<String, Notified> shown = {};

  /// The kinds whose page in the system is open.
  final List<String> opened = [];

  /// How often the phone made a sound.
  int sounds = 0;

  /// Presses a button of the notification [tag], and tells whether that is
  /// done. [about] is for one that an earlier run showed.
  Future<bool> press(
    String tag, {
    String? answer,
    String? about,
    String id = 'press',
    Duration ago = Duration.zero,
  }) async {
    final press = {
      'id': id,
      'about': about ?? shown[tag]!.about,
      'pressedMs': DateTime.now().subtract(ago).millisecondsSinceEpoch,
      'answer': answer,
    };
    final done = Completer<ByteData?>();
    await _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'world.obby.mobile/background',
      const StandardMethodCodec().encodeMethodCall(MethodCall('press', press)),
      done.complete,
    );
    return const StandardMethodCodec().decodeEnvelope((await done.future)!)
        as bool;
  }

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'allow':
        return allows;
      case 'isAllowed':
        await isAsked;
        return allows;
      case 'nameOfApp':
        return names[call.arguments];
      case 'openSettings':
        opened.add(call.arguments as String);
      case 'shown':
        await Future<void>.delayed(listsAfter);
        return [for (final one in shown.values) one.about];
      case 'remove':
        shown.remove(call.arguments);
      case 'show':
        final {
          'tag': String tag,
          'channel': String? channel,
          'network': String network,
          'hidden': String hidden,
          'isNews': bool isNews,
          'note': String? note,
          'about': String about,
          'canAnswer': bool canAnswer,
          'makesSound': bool makesSound,
          'messages': List<Object?> messages,
        } = call.arguments as Map<Object?, dynamic>;
        if (!isNews && !shown.containsKey(tag)) return null;
        if (makesSound) sounds++;
        shown[tag] = (
          channel: channel,
          network: network,
          hidden: hidden,
          note: note,
          about: about,
          canAnswer: canAnswer,
          says: [
            for (final message in messages.cast<Map<Object?, Object?>>())
              '${message['sender'] ?? 'me'}: ${message['text']}',
          ],
        );
    }
    return null;
  }
}
