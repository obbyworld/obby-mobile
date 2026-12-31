import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Notified = ({
  String? channel,
  String network,
  String hidden,
  List<String> says,
  String? note,
  bool isEncrypted,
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

  /// What is on the screen, by its tag.
  final Map<String, Notified> shown = {};

  /// The kinds whose page in the system is open.
  final List<String> opened = [];

  /// How often the phone made a sound.
  int sounds = 0;

  /// Runs [call] without a window, and tells whether it is done.
  Future<bool> run(Map<String, String> call) async {
    final done = Completer<ByteData?>();
    await _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'world.obby.mobile/background',
      const StandardMethodCodec().encodeMethodCall(MethodCall('run', call)),
      done.complete,
    );
    return const StandardMethodCodec().decodeEnvelope((await done.future)!)
        as bool;
  }

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'allow':
        return allows;
      case 'openSettings':
        opened.add(call.arguments as String);
      case 'shown':
        return shown.keys.toList();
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
          'isEncrypted': bool isEncrypted,
          'messages': List<Object?> messages,
        } = call.arguments as Map<Object?, dynamic>;
        if (isNews) sounds++;
        if (!isNews && !shown.containsKey(tag)) return null;
        shown[tag] = (
          channel: channel,
          network: network,
          hidden: hidden,
          note: note,
          isEncrypted: isEncrypted,
          says: [
            for (final message in messages.cast<Map<Object?, Object?>>())
              '${message['sender']}: ${message['text']}',
          ],
        );
    }
    return null;
  }
}
