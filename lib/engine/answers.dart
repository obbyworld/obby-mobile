import 'dart:async';

import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';

/// What came of a command. When it did not work, the event is what the server
/// or the engine said against it, or null when nothing came in time.
typedef Answer = ({bool worked, ObbyEvent? event});

final _error = RegExp(r'^([45]\d\d|697|972)$');

/// The engine does not say which command an event answers, so whoever asks has
/// to know the answer when it comes.
extension Answers on Session {
  /// The first event after [after] that passes [test], or null when none came
  /// in time.
  Future<ObbyEvent?> firstEvent(
    bool Function(ObbyEvent event) test, {
    required void Function() after,
    Duration patience = const Duration(seconds: 30),
  }) async {
    final answer = Completer<ObbyEvent?>();
    void end([ObbyEvent? event]) {
      if (!answer.isCompleted) answer.complete(event);
    }

    final listening = events.expand((events) => events).listen((event) {
      if (test(event)) end(event);
    }, onDone: end);
    final running = Timer(patience, end);
    after();
    final event = await answer.future;
    running.cancel();
    unawaited(listening.cancel());
    return event;
  }

  /// Waits for what [isDone] knows, or for an error that names one of [about]:
  /// the channel, the person or the command.
  Future<Answer> ask(
    Command command, {
    required bool Function(ObbyEvent event) isDone,
    required List<String> about,
  }) async {
    final event = await firstEvent(
      (event) => isDone(event) || _isRefusal(event, about),
      after: () => send(command),
      patience: _patience,
    );
    return (worked: event != null && isDone(event), event: event);
  }

  /// Puts [mask] on a list of a channel, such as `b` for its bans, or takes it
  /// off. A server can leave it out without a word, so only the list itself
  /// says that it worked.
  Future<Answer> changeMask(
    String channel,
    String list,
    String mask, {
    required bool set,
  }) async {
    ObbyEvent? refusal;
    final listed = await firstEvent(
      (event) {
        if (event case ObbyEventMasksListed(channel: final name, :final mode)) {
          return mode == list && fold(name) == fold(channel);
        }
        if (!_isRefusal(event, [channel, 'MODE'])) return false;
        // The list was refused as well.
        if (refusal != null) return true;
        refusal = event;
        return false;
      },
      after: () => this
        ..send(
          CommandSetMode(
            target: channel,
            modes: '${set ? '+' : '-'}$list',
            args: [mask],
          ),
        )
        ..send(CommandListMasks(channel: channel, mode: list)),
      patience: _patience,
    );
    if (listed is! ObbyEventMasksListed) {
      return (worked: false, event: refusal);
    }
    final isListed = listed.masks.any((it) => fold(it.mask) == fold(mask));
    return (worked: isListed == set, event: refusal ?? listed);
  }

  bool _isRefusal(ObbyEvent event, List<String> about) => switch (event) {
    // Our nick comes first, and the text for people last.
    ObbyEventRawLine(
      message: RawMessage(:final command, params: [_, ...final names, _]),
    )
        when _error.hasMatch(command) =>
      names.any((name) => about.any((it) => fold(it) == fold(name))),
    ObbyEventServerReply(severity: Severity.fail, :final command) =>
      about.contains(command),
    ObbyEventCommandRefused() || ObbyEventLineRefused() => true,
    _ => false,
  };
}

const _patience = Duration(seconds: 10);
