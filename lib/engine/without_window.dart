import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';

/// For a run without a window, where no frames come and so the live values of a
/// session stand still.
extension WithoutWindow on Session {
  /// Ends when [chat] takes messages, or with false after [patience].
  Future<bool> untilOpen(
    String chat, {
    Duration patience = const Duration(seconds: 15),
  }) async {
    final waited = Stopwatch()..start();
    var isAlive = false;
    while (true) {
      isAlive = isAlive || await _isAnswering();
      if (isAlive && await _isOpen(chat)) return true;
      if (waited.elapsed > patience) return false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// A link can be long gone when the system lets us run again, and what we
  /// send there is lost. So the server has to say something first.
  Future<bool> _isAnswering() async {
    final now = await readState();
    if (now == null || now.phase != .registered) return false;
    final me = now.me.nick;
    final answer = await firstEvent(
      (event) => switch (event) {
        ObbyEventModelChanged(change: ModelChangeWhoisReceived(:final nick)) =>
          fold(nick) == fold(me),
        _ => false,
      },
      after: () => send(CommandWhois(nick: me)),
      patience: const Duration(seconds: 3),
    );
    return answer != null;
  }

  Future<bool> _isOpen(String chat) async {
    if (!isChannel(chat)) return keys.value != .loading;
    final channel = await readTarget(chat);
    return channel != null && channel.memberCount > 0 && channel.mayWrite;
  }

  /// Whether a message to [chat] would leave as the reader expects it. When
  /// [isEncrypted], they saw that others encrypt there.
  Future<bool> mayAnswer(String chat, {required bool isEncrypted}) async {
    if (isChannel(chat)) return true;
    if (keys.value.isBlocking ||
        encryptionRequests.value.containsKey(fold(chat))) {
      return false;
    }
    final isPlain = await sendsPlain(chat);
    return isPlain != null && !(isPlain && isEncrypted);
  }

  /// Sends [command], and tells how it ended, or null when nobody did in time.
  Future<ObbyEvent?> sendAndHear(
    CommandSend command, {
    Duration patience = const Duration(seconds: 8),
  }) => firstEvent(
    (event) => switch (event) {
      ObbyEventSendConfirmed(:final id) ||
      ObbyEventSendFailed(:final id) => id == command.id,
      _ => false,
    },
    after: () => send(command),
    patience: patience,
  );

  /// Gives what we did a moment to reach the server and the disk.
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    await finishSaving();
  }
}
