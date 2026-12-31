import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';

import 'moderation_fixture.dart';
import 'people.dart';

NamedMode _mode(String name, NamedModeKind kind, [String? letter]) =>
    NamedMode(name: name, kind: kind, letter: letter);

/// What a server with `draft/named-modes` offers, as ObbyIRCd does.
final List<NamedMode> namedModes = [
  _mode('ban', .list, 'b'),
  _mode('banex', .list, 'e'),
  _mode('invex', .list, 'I'),
  _mode('op', .membership, 'o'),
  _mode('key', .parameter, 'k'),
  _mode('limit', .parameterWhenSet, 'l'),
  _mode('obsidianirc/floodprot', .parameterWhenSet, 'f'),
  _mode('obsidianirc/floodprot-profile', .parameterWhenSet, 'F'),
  _mode('obsidianirc/history', .parameterWhenSet, 'H'),
  _mode('inviteonly', .flag, 'i'),
  _mode('moderated', .flag, 'm'),
  _mode('noextmsg', .flag, 'n'),
  _mode('secret', .flag, 's'),
  _mode('topiclock', .flag, 't'),
  _mode('permanent', .flag, 'P'),
  _mode('obsidianirc/issecure', .flag, 'Z'),
  _mode('obsidianirc/nocolor', .flag, 'c'),
  _mode('obsidianirc/delayjoin', .flag, 'D'),
  _mode('regonly', .flag, 'R'),
  _mode('example.org/quiet-hours', .flag),
];

/// A channel as the server has it. It takes every change unless [refuses] has
/// its letter.
final class TeaRoom {
  new _(this.server, this._targets);

  static Future<TeaRoom> start(
    WidgetTester tester, {
    String rank = '@',
    Allowed maySetTopic = .yes,
    bool isNamed = true,
    Map<String, String?> modes = const {'n': null, 't': null},
    List<String> caps = const ['draft/metadata-2', 'draft/channel-rename'],
    Map<String, String> isupport = const {},
  }) async {
    final targets = [
      TargetSummary.fromJson({
        ...savedTarget('#tea').toJson(),
        'topic': 'Week one',
        'may_change_modes': (rank == '@' ? Allowed.yes : Allowed.no).name,
        'may_set_topic': maySetTopic.name,
        'modes': modes,
        'channel_metadata': {'display-name': 'Tea room'},
      }),
    ];
    final server = await Moderated.start(
      tester,
      people: [
        ...teaRoom.where((it) => it.person.nick != 'maya'),
        member(person('maya'), rank),
      ],
      targets: targets,
      caps: caps,
      isupport: {'PREFIX': '(qaohv)~&@%+', 'MODES': '12', ...isupport},
      offeredModes: isNamed ? namedModes : const [],
    );
    final room = TeaRoom._(server, targets);
    server.answers = room._answer;
    return room;
  }

  final Moderated server;
  final List<TargetSummary> _targets;

  /// The letters that it refuses, with what it says.
  final Map<String, ObbyEvent> refuses = {};

  /// What it makes of a value.
  String Function(String value) spells = (value) => value;

  final Map<String, List<ListedMask>> lists = {};

  List<ObbyEvent> _answer(Command command) => switch (command) {
    CommandSetMode(:final modes, :final args) => _setModes(modes, [...args]),
    CommandSetNamedMode(:final name, set: final isSet) => _change({
      'named_modes': {..._targets.single.namedModes, if (isSet) name: null}
        ..removeWhere((key, _) => key == name && !isSet),
    }),
    CommandListMasks(:final mode) => [
      ObbyEventMasksListed(
        channel: '#Tea',
        mode: mode,
        masks: lists[mode] ?? const [],
      ),
    ],
    CommandSetTopic(:final topic) => [
      ..._change({'topic': topic}),
      changed(ModelChangeChannelTopicChanged(channel: '#Tea', topic: topic)),
    ],
    CommandSetMetadata(:final key, :final value) => [
      ..._change({
        'channel_metadata': {..._targets.single.channelMetadata, key: ?value},
      }),
      changed(ModelChangeMetadataChanged(target: '#Tea', key: key)),
    ],
    CommandRenameChannel(:final newName) => [
      changed(ModelChangeChannelRenamed(from: '#Tea', to: newName)),
    ],
    _ => const [],
  };

  List<ObbyEvent> _setModes(String letters, List<String> args) {
    var isOn = true;
    final modes = {..._targets.single.modes};
    final refusals = <ObbyEvent>[];
    for (final letter in letters.split('')) {
      if (letter == '+' || letter == '-') {
        isOn = letter == '+';
        continue;
      }
      final kind = namedModes.firstWhere((it) => it.letter == letter).kind;
      final value = switch (kind) {
        .flag => null,
        .parameterWhenSet when !isOn => null,
        _ => args.removeAt(0),
      };
      if (refuses[letter] case final refusal?) {
        refusals.add(refusal);
      } else if (kind == .list) {
        final masks = lists[letter] ??= [];
        isOn
            ? masks.add(ListedMask(mask: spells(value!), by: 'maya!u@h'))
            : masks.removeWhere((it) => it.mask == value);
      } else if (isOn) {
        modes[letter] = value == null ? null : spells(value);
      } else {
        modes.remove(letter);
      }
    }
    return [
      ...refusals,
      ..._change({'modes': modes}),
    ];
  }

  List<ObbyEvent> _change(Map<String, Object?> what) {
    _targets[0] = TargetSummary.fromJson({
      ..._targets.single.toJson(),
      ...what,
    });
    return [
      changed(
        ModelChangeChannelModesChanged(
          channel: '#Tea',
          modes: _targets.single.modes,
          namedModes: _targets.single.namedModes,
        ),
      ),
    ];
  }
}
