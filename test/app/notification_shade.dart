import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Notified = ({
  String? channel,
  String network,
  String hidden,
  List<String> says,
});

/// The notifications of a phone.
final class NotificationShade {
  new(WidgetTester tester, {this.allows = true}) {
    const channel = MethodChannel('world.obby.mobile/notifications');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  bool allows;

  /// What is on the screen, by its tag.
  final Map<String, Notified> shown = {};

  /// How often the phone made a sound.
  int sounds = 0;

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'allow':
        return allows;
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
          'messages': List<Object?> messages,
        } = call.arguments as Map<Object?, dynamic>;
        if (isNews) sounds++;
        if (!isNews && !shown.containsKey(tag)) return null;
        shown[tag] = (
          channel: channel,
          network: network,
          hidden: hidden,
          says: [
            for (final message in messages.cast<Map<Object?, Object?>>())
              '${message['sender']}: ${message['text']}',
          ],
        );
    }
    return null;
  }
}
