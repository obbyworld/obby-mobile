import 'dart:async';

import 'package:collection/collection.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/channel_modes.dart';
import 'package:obby_mobile/engine/session.dart';

/// What came of a command. When it did not work, the event is what the server
/// or the engine said against it, or null when nothing came in time.
typedef Answer = ({bool worked, ObbyEvent? event});

final _error = RegExp(r'^([45]\d\d|696|97[24])$');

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

  /// Sends a command that has no id. Waits for what [isDone] knows, or for an
  /// error that names one of [about]: the channel, the person or the command.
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

  /// Sends the command that [make] gives an id, and waits for how it ended. A
  /// server that does not say so can only name [channel] or one of [about] in
  /// an error.
  Future<Answer> confirm(
    String channel,
    Command Function(int? id) make, {
    List<String> about = const [],
  }) async {
    if (!state.value.confirmsCommands) {
      send(make(null));
      // A server answers in order, so a refusal comes before the modes.
      return await ask(
        CommandRequestModes(channel: channel),
        isDone: (event) => switch (event) {
          ObbyEventModelChanged(
            change: ModelChangeChannelModesChanged(channel: final name),
          ) =>
            fold(name) == fold(channel),
          _ => false,
        },
        about: [channel, ...about, 'KICK', 'INVITE', 'TOPIC', 'MODE'],
      );
    }
    final id = Session.newId();
    final event = await firstEvent(
      (event) => switch (event) {
        ObbyEventSendConfirmed(id: final ended) ||
        ObbyEventSendFailed(id: final ended) => ended == id,
        _ => false,
      },
      after: () => send(make(id)),
    );
    return (worked: event is ObbyEventSendConfirmed, event: event);
  }

  /// Asks for a list of a channel, such as `b` for its bans.
  Future<Answer> listMasks(String channel, String list) => ask(
    CommandListMasks(channel: channel, mode: list),
    isDone: (event) => switch (event) {
      ObbyEventMasksListed(channel: final name, :final mode) =>
        mode == list && fold(name) == fold(channel),
      _ => false,
    },
    about: [channel, 'MODE'],
  );

  /// Puts [mask] on a list of a channel, or takes it off.
  Future<Answer> changeMask(
    String channel,
    String list,
    String mask, {
    required bool set,
  }) => confirm(
    channel,
    (id) => CommandSetMode(
      id: id,
      target: channel,
      modes: '${set ? '+' : '-'}$list',
      args: [mask],
    ),
  );

  /// Gives the modes of a channel the texts in [wanted], as
  /// [ModeText.textIn] reads them. What the server left as it was comes back,
  /// with the reason if it gave one. A server can refuse one of several modes
  /// in a line, so only the channel itself says which of them worked.
  Future<Map<NamedMode, ObbyEvent?>> changeModes(
    String channel,
    Map<NamedMode, String> wanted,
  ) async {
    Map<NamedMode, String> textsOf(TargetSummary? target) => {
      for (final mode in wanted.keys)
        mode: mode.textIn(
          target?.modes ?? const {},
          target?.namedModes ?? const {},
        ),
    };
    final before = textsOf(targetOf(channel).value);
    final changes = _modeCommands(channel, wanted, before);
    final answers = [
      for (final (:modes, :make) in changes)
        await confirm(
          channel,
          make,
          about: [for (final mode in modes) ?mode.letter],
        ),
    ];
    final now = textsOf(await readTarget(channel));
    return {
      for (final (index, (:modes, make: _)) in changes.indexed)
        for (final mode in modes)
          // A server can spell a value in another way.
          if (now[mode] != wanted[mode] &&
              (wanted[mode]!.isEmpty || now[mode] == before[mode]))
            mode: answers[index].worked ? null : answers[index].event,
    };
  }

  /// As few lines as the server takes, since everybody in the channel sees
  /// each.
  List<({Iterable<NamedMode> modes, Command Function(int? id) make})>
  _modeCommands(
    String channel,
    Map<NamedMode, String> wanted,
    Map<NamedMode, String> before,
  ) {
    String? valueOf(NamedMode mode) => switch ((mode.kind, wanted[mode]!)) {
      (NamedModeKind.flag, _) || (NamedModeKind.parameterWhenSet, '') => null,
      (_, '') => before[mode],
      (_, final text) => text,
    };
    final most = switch (state.value.isupport['MODES']) {
      null => 3,
      final count => int.tryParse(count) ?? 12,
    };
    return [
      for (final MapEntry(key: mode, value: text) in wanted.entries)
        if (mode.letter == null)
          (
            modes: [mode],
            make: (id) => CommandSetNamedMode(
              id: id,
              channel: channel,
              name: mode.name,
              set: text.isNotEmpty,
              value: valueOf(mode),
            ),
          ),
      for (final some
          in wanted.keys.where((it) => it.letter != null).slices(most))
        (
          modes: some,
          make: (id) => CommandSetMode(
            id: id,
            target: channel,
            modes: [
              for (final mode in some)
                '${wanted[mode]!.isEmpty ? '-' : '+'}${mode.letter}',
            ].join(),
            args: [for (final mode in some) ?valueOf(mode)],
          ),
        ),
    ];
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
