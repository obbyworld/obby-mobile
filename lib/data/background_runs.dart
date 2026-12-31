import 'package:flutter/services.dart';
import 'package:obby_mobile/data/system_notifications.dart';

/// What the system gave us a while without a window for.
sealed class BackgroundRun {
  const new(this.about);

  final NotifiedChat about;

  static BackgroundRun? _of(Object? call) => switch (call) {
    {
      'what': 'answer',
      'tag': final String tag,
      'text': final String text,
      'isEncrypted': final String isEncrypted,
    } =>
      switch (NotifiedChat.fromTag(tag)) {
        final chat? => AnswerChat(
          chat,
          text,
          isEncrypted: isEncrypted == 'true',
        ),
        null => null,
      },
    {'what': 'markRead', 'tag': final String tag} =>
      switch (NotifiedChat.fromTag(tag)) {
        final chat? => MarkChatRead(chat),
        null => null,
      },
    _ => null,
  };
}

/// The reader answered in the notification.
final class AnswerChat extends BackgroundRun {
  const new(super.about, this.text, {required this.isEncrypted});

  final String text;

  /// Whether what they answered to came encrypted.
  final bool isEncrypted;
}

final class MarkChatRead extends BackgroundRun {
  const new(super.about);
}

const _channel = OptionalMethodChannel('world.obby.mobile/background');

/// Hands every run to [act], also those from before now. It tells whether that
/// is done, or else the system asks again later.
Future<void> onBackgroundRun(
  Future<bool> Function(BackgroundRun run) act,
) async {
  _channel.setMethodCallHandler(
    (call) async => switch (BackgroundRun._of(call.arguments)) {
      final run? => await act(run),
      null => true,
    },
  );
  await _channel.invokeMethod<void>('ready');
}
