import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/saying.dart';
import 'package:obby_mobile/engine/session.dart';

/// For a run without a window, where no frames come and so the live values of a
/// session stand still.
extension WithoutWindow on Session {
  /// Ends when we are in [chat], or with false after [patience]. With [toWrite]
  /// it also has to take our messages.
  Future<bool> untilOpen(
    String chat, {
    bool toWrite = true,
    Duration patience = const Duration(seconds: 15),
  }) async {
    final waited = Stopwatch()..start();
    var isAlive = false;
    while (true) {
      isAlive = isAlive || await _isAnswering();
      if (isAlive && await _isOpen(chat, toWrite: toWrite)) return true;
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

  Future<bool> _isOpen(String chat, {required bool toWrite}) async {
    if (!isChannel(chat)) return !toWrite || keys.value != .loading;
    final channel = await readTarget(chat);
    return channel != null &&
        channel.memberCount > 0 &&
        (!toWrite || channel.mayWrite);
  }

  /// Whether a message to [chat] would leave as the reader expects it. They saw
  /// whether the chat [wasEncrypted], and the [account] of whoever wrote.
  Future<bool> mayAnswer(
    String chat, {
    required bool wasEncrypted,
    required String? account,
  }) async {
    if (isChannel(chat)) return true;
    if (keys.value.isBlocking ||
        encryptionRequests.value.containsKey(fold(chat))) {
      return false;
    }
    final now = (await readPerson(chat))?.account;
    if (account != null && now != null && account != now) return false;
    return !wasEncrypted || !await sendsPlain(chat);
  }

  /// Sends [command], and tells whether it left, or null when nobody knows.
  Future<bool?> sendAndHear(CommandSend command) async {
    final event = await firstEvent(
      (event) => switch (event) {
        ObbyEventSendConfirmed(:final id) ||
        ObbyEventSendFailed(:final id) => id == command.id,
        _ => false,
      },
      after: () => send(command),
      patience: const Duration(seconds: 6),
    );
    return switch (event) {
      ObbyEventSendConfirmed() => true,
      ObbyEventSendFailed(:final reason) => switch (reason) {
        SendFailureUnanswered() || SendFailureDisconnected() => null,
        SendFailureRefused() ||
        SendFailureMissingCapability() ||
        SendFailureInvalid() ||
        SendFailureInsecureLink() ||
        SendFailureTooLong() ||
        SendFailureWithheld() => false,
      },
      _ => null,
    };
  }

  /// Ends when all that we missed is here and saved, or some of it after
  /// [patience].
  Future<void> settle({Duration patience = const Duration(seconds: 10)}) async {
    if (!isCaughtUp.value) {
      await firstEvent(
        (event) => event is ObbyEventCaughtUp,
        after: () {},
        patience: patience,
      );
    }
    await finishSaving();
  }
}
