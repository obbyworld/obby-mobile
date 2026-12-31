import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/channel_modes.dart';
import 'package:obby_mobile/engine/session.dart';

/// What came of a command. When it did not work, the event is what the server
/// or the engine said against it, or null when nothing came in time.
typedef Answer = ({bool worked, ObbyEvent? event});

/// The codes of refusals, without those for a message or for a join.
final _error = RegExp(r'^(4(?!04|05|7[1345])\d\d|5\d\d|263|696|742|97[24])$');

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
  /// error about it that begins with one of [about]: the channel, the person or
  /// the command.
  Future<Answer> ask(
    Command command, {
    required bool Function(ObbyEvent event) isDone,
    required List<String> about,
  }) async {
    final event = await firstEvent(
      (event) =>
          isDone(event) ||
          event is ObbyEventEventsLost ||
          _isRefusal(event, [command], about),
      after: () => send(command),
      patience: _patience,
    );
    return (worked: event != null && isDone(event), event: event);
  }

  /// Makes [nick] leave [channel]. They may come back.
  Future<Answer> kick(String channel, String nick, {String reason = ''}) =>
      _confirm(
        (id) => CommandKick(
          id: id,
          channel: channel,
          nick: nick,
          reason: reason.trim().isEmpty ? null : reason.trim(),
        ),
        about: [channel, nick, 'KICK'],
        hasHappened: () async {
          final members = await readMembers(channel);
          return members.isNotEmpty && !members.any((it) => _isFor(it, nick));
        },
      );

  Future<Answer> changeRank(
    String channel,
    String nick,
    RankRight rank, {
    required bool give,
  }) => _confirm(
    (id) => CommandSetMode(
      id: id,
      target: channel,
      modes: '${give ? '+' : '-'}${rank.mode}',
      args: [nick],
    ),
    about: [channel, nick, 'MODE', rank.mode],
    hasHappened: () async => (await readMembers(channel)).any(
      (it) => _isFor(it, nick) && it.prefixes.contains(rank.prefix) == give,
    ),
  );

  bool _isFor(Member member, String nick) =>
      fold(member.person.nick) == fold(nick);

  Future<Answer> setTopic(String channel, String topic) {
    final before = targetOf(channel).value?.topic;
    return _confirm(
      (id) => CommandSetTopic(id: id, channel: channel, topic: topic),
      about: [channel, 'TOPIC'],
      hasHappened: () async {
        final now = await readTarget(channel);
        // A server can cut it.
        return now != null &&
            ((now.topic ?? '') == topic || now.topic != before);
      },
    );
  }

  Future<Answer> invite(String channel, String nick) {
    Command invite(int? id) =>
        CommandInvite(id: id, nick: nick, channel: channel);
    final about = [channel, nick, 'INVITE'];
    return state.value.confirmsCommands
        ? _ending(invite, about)
        : ask(
            invite(null),
            isDone: (event) => switch (event) {
              ObbyEventInvited(channel: final where, nick: final who) =>
                fold(where) == fold(channel) && fold(who) == fold(nick),
              _ => false,
            },
            about: about,
          );
  }

  /// Sends the command that [make] gives an id. A server may refuse it in words
  /// alone, or without any, so [hasHappened] decides unless it said no.
  Future<Answer> _confirm(
    Command Function(int? id) make, {
    required List<String> about,
    required Future<bool> Function() hasHappened,
  }) async {
    final answer = await _ending(make, about);
    if (!answer.worked && answer.event != null) return answer;
    return (worked: await hasHappened(), event: answer.event);
  }

  /// Sends a command, and waits until the server is done with it. It worked as
  /// far as the server says.
  Future<Answer> _ending(
    Command Function(int? id) make,
    List<String> about,
  ) async {
    if (!state.value.confirmsCommands) {
      final (:end, :refusals) = await _finish([make(null)], about);
      final refusal = refusals.firstOrNull;
      return (worked: end != null && refusal == null, event: refusal ?? end);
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

  /// Sends [commands] to a server that does not say how they ended. It takes
  /// our lines in order, so it is done with them once it tells who we are. Then
  /// that is the `end`, or null when it never came.
  Future<({ObbyEvent? end, List<ObbyEvent> refusals})> _finish(
    List<Command> commands,
    List<String> about,
  ) async {
    final me = state.value.me.nick;
    final refusals = <ObbyEvent>[];
    final end = await firstEvent(
      (event) {
        if (_isRefusal(event, commands, about)) refusals.add(event);
        return switch (event) {
          ObbyEventModelChanged(
            change: ModelChangeWhoisReceived(:final nick),
          ) =>
            fold(nick) == fold(me),
          ObbyEventEventsLost() => true,
          _ => false,
        };
      },
      after: () => [...commands, CommandWhois(nick: me)].forEach(send),
      patience: _patience,
    );
    return (end: end is ObbyEventEventsLost ? null : end, refusals: refusals);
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

  /// Puts [mask] on a list of a channel, or takes it off. A server can say that
  /// it is done and leave the list as it is, so the list itself decides. The
  /// event is then the list as it is now.
  Future<Answer> changeMask(
    String channel,
    String list,
    String mask, {
    required bool set,
  }) async {
    final (before, answer) = await (
      listMasks(channel, list),
      _ending(
        (id) => CommandSetMode(
          id: id,
          target: channel,
          modes: '${set ? '+' : '-'}$list',
          args: [mask],
        ),
        [channel, 'MODE', list],
      ),
    ).wait;
    if (!answer.worked && state.value.confirmsCommands) return answer;
    final after = await listMasks(channel, list);
    final masks = _masksIn(after);
    if (masks == null) return answer;
    final isListed = masks.any((it) => fold(it) == fold(mask));
    // A server can spell it in another way.
    final hasChanged = !setEquals(masks, _masksIn(before) ?? masks);
    return isListed == set || answer.worked && hasChanged
        ? (worked: true, event: after.event)
        : (worked: false, event: answer.worked ? after.event : answer.event);
  }

  static Set<String>? _masksIn(Answer answer) => switch (answer.event) {
    ObbyEventMasksListed(:final masks) => {for (final it in masks) it.mask},
    _ => null,
  };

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
    final reasons = await _sendModes(
      _modeCommands(channel, wanted, before),
      about: [
        channel,
        'MODE',
        'PROP',
        for (final mode in wanted.keys) ?mode.letter,
      ],
    );
    final now = textsOf(await readTarget(channel));
    return {
      for (final mode in wanted.keys)
        // A server can spell a value in another way.
        if (now[mode] != wanted[mode] &&
            (wanted[mode]!.isEmpty || now[mode] == before[mode]))
          mode: reasons[mode],
    };
  }

  /// Sends all lines at once. Returns what the server said against each mode.
  Future<Map<NamedMode, ObbyEvent?>> _sendModes(
    List<_ModeCommand> lines, {
    required List<String> about,
  }) async {
    if (state.value.confirmsCommands) {
      final answers = await [
        for (final (modes: _, :make) in lines) _ending(make, about),
      ].wait;
      return {
        for (final (index, (:modes, make: _)) in lines.indexed)
          for (final mode in modes)
            mode: answers[index].worked ? null : answers[index].event,
      };
    }
    final (end: _, :refusals) = await _finish([
      for (final (modes: _, :make) in lines) make(null),
    ], about);
    final modes = [for (final (:modes, make: _) in lines) ...modes];
    return {
      for (final mode in modes)
        mode:
            refusals.firstWhereOrNull((it) => _names(it, mode)) ??
            refusals.firstWhereOrNull((it) => !modes.any((m) => _names(it, m))),
    };
  }

  static bool _names(ObbyEvent event, NamedMode mode) =>
      event is ObbyEventRawLine && event.message.params.contains(mode.letter);

  /// As few lines as the server takes, since everybody in the channel sees
  /// each.
  List<_ModeCommand> _modeCommands(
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

  bool _isRefusal(
    ObbyEvent event,
    List<Command> commands,
    List<String> about,
  ) => switch (event) {
    // Our nick comes first, and the text for people last.
    ObbyEventRawLine(
      message: RawMessage(:final command, params: [_, final name, ..., _]),
    )
        when _error.hasMatch(command) =>
      about.any((it) => fold(it) == fold(name)),
    ObbyEventServerReply(severity: Severity.fail, :final command) ||
    ObbyEventLineRefused(:final command) => about.contains(command),
    ObbyEventCommandRefused(:final command) => commands.any(
      (it) => it.toJson()['type'] == command,
    ),
    _ => false,
  };
}

typedef _ModeCommand = ({
  Iterable<NamedMode> modes,
  Command Function(int? id) make,
});

const _patience = Duration(seconds: 10);
