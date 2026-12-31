import 'dart:async';

import 'package:collection/collection.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/channel_modes.dart';
import 'package:obby_mobile/engine/session.dart';

/// What came of a command. When it did not work, the event is what the server
/// or the engine said against it, or null when nothing came in time.
typedef Answer = ({bool worked, ObbyEvent? event});

final _error = RegExp(r'^([45]\d\d|69[67]|97[24])$');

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
    return isListed == set
        ? (worked: true, event: listed)
        : (worked: false, event: refusal ?? listed);
  }

  /// Gives the modes of a channel the texts in [wanted], as
  /// [ModeText.textIn] reads them. What the server left as it was comes back,
  /// with the reason if it gave one. A server can refuse a mode it has set, so
  /// again only the channel itself says what worked.
  Future<Map<NamedMode, ObbyEvent?>> changeModes(
    String channel,
    Map<NamedMode, String> wanted,
  ) async {
    Map<NamedMode, String> read(
      Map<String, String?> modes,
      Map<String, String?> namedModes,
    ) => {for (final mode in wanted.keys) mode: mode.textIn(modes, namedModes)};
    final target = targetOf(channel).value;
    final before = read(target?.modes ?? const {}, target?.namedModes ?? {});
    var now = before;
    final refusals = <ObbyEvent>[];
    await firstEvent(
      (event) {
        switch (event) {
          case ObbyEventModelChanged(
                change: ModelChangeChannelModesChanged(
                  channel: final name,
                  :final modes,
                  :final namedModes,
                ),
              )
              when fold(name) == fold(channel):
            now = read(modes, namedModes);
          // It comes after all modes of the channel.
          case ObbyEventRawLine(
            message: RawMessage(command: '329', params: [_, final name, ...]),
          ):
            return fold(name) == fold(channel);
          case ObbyEventCommandRefused():
            refusals.add(event);
            return true;
          case _
              when _isRefusal(event, [
                channel,
                'MODE',
                for (final mode in wanted.keys) ?mode.letter,
              ]):
            refusals.add(event);
          case _:
        }
        return false;
      },
      after: () {
        _modeCommands(channel, wanted, before).forEach(send);
        send(CommandRequestModes(channel: channel));
      },
      patience: _patience,
    );
    return {
      for (final MapEntry(key: mode, value: text) in wanted.entries)
        // A server can spell a value in another way.
        if (now[mode] != text && (text.isEmpty || now[mode] == before[mode]))
          mode:
              refusals.where((it) => _names(it, mode.letter)).firstOrNull ??
              refusals
                  .where(
                    (it) => !wanted.keys.any((it2) => _names(it, it2.letter)),
                  )
                  .firstOrNull,
    };
  }

  /// As few lines as the server takes, since everybody in the channel sees
  /// each.
  List<Command> _modeCommands(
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
          CommandSetNamedMode(
            channel: channel,
            name: mode.name,
            set: text.isNotEmpty,
            value: valueOf(mode),
          ),
      for (final some
          in wanted.keys.where((it) => it.letter != null).slices(most))
        CommandSetMode(
          target: channel,
          modes: [
            for (final mode in some)
              '${wanted[mode]!.isEmpty ? '-' : '+'}${mode.letter}',
          ].join(),
          args: [for (final mode in some) ?valueOf(mode)],
        ),
    ];
  }

  static bool _names(ObbyEvent event, String? letter) =>
      event is ObbyEventRawLine && event.message.params.contains(letter);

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
