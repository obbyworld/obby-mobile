import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';

import 'members_fixture.dart';
import 'people.dart';

const unrealBans = ExtendedBans(
  timed: '~time:',
  mute: '~quiet:',
  account: '~account:',
);

/// A channel where we are maya, an op, and two people share an address.
final List<Member> teaRoom = [
  member(
    Person.fromJson({
      ...person('ada', account: 'ada_l').toJson(),
      'host': 'cafe.example.org',
    }),
  ),
  member(
    Person.fromJson({...person('bob').toJson(), 'host': 'Cafe.example.org'}),
    '+',
  ),
  member(person('maya'), '@'),
];

ObbyEvent refused(String code, List<String> params) => ObbyEventRawLine(
  message: RawMessage(tags: const [], command: code, params: params),
);

ObbyEvent changed(ModelChange change) => ObbyEventModelChanged(change: change);

/// A server that notes what we send. [answers] can change while it runs.
final class Moderated {
  new _(this._people);

  static Future<Moderated> start(
    WidgetTester tester, {
    List<Member>? people,
    Map<String, String> isupport = const {'PREFIX': '(qaohv)~&@%+'},
    List<TargetSummary> targets = const [],
    List<String> caps = const ['draft/metadata-2'],
    String? account,
    List<NamedMode> offeredModes = const [],
  }) async {
    final all = Moderated._(people ?? [...teaRoom]);
    all.session = (await serverWith(
      tester,
      all._people,
      isupport: isupport,
      targets: targets,
      caps: caps,
      account: account,
      offeredModes: offeredModes,
      extendedBans: unrealBans,
      onSend: (command) {
        if (command is! CommandListMasks) all.sent.add(command);
        return all._ended(command, all.answers(command));
      },
    )).session;
    // The app reads who is here as soon as somebody opens the menu.
    all.session.membersOf('#tea').addListener(() {});
    await settle(tester);
    all.sent.clear();
    return all;
  }

  final List<Member> _people;

  /// Its bans, as long as [answers] says nothing of them.
  final List<String> bans = [];

  /// Leaves out a ban without a word.
  bool dropsBans = false;

  /// The engine ends each command that has an id, and takes the refusal.
  List<ObbyEvent> _ended(Command command, List<ObbyEvent> answers) {
    if (command is CommandListMasks && answers.isEmpty) {
      return [
        ObbyEventMasksListed(
          channel: '#tea',
          mode: 'b',
          masks: [for (final mask in bans) ListedMask(mask: mask)],
        ),
      ];
    }
    final id = command.toJson()['id'] as int?;
    if (id == null || command is CommandSend) return answers;
    final refusal = answers.whereType<ObbyEventRawLine>().firstOrNull?.message;
    if (command case CommandSetMode(:final modes, args: [final mask])
        when refusal == null && !dropsBans) {
      if (modes == '+b') bans.add(mask);
      if (modes == '-b') bans.remove(mask);
    }
    return [
      ...answers.where((it) => it is! ObbyEventRawLine),
      if (refusal == null) ..._happened(command),
      if (refusal == null)
        ObbyEventSendConfirmed(id: id)
      else
        ObbyEventSendFailed(
          id: id,
          reason: SendFailureRefused(
            code: refusal.command,
            text: refusal.params.last,
          ),
        ),
    ];
  }

  List<ObbyEvent> _happened(Command command) {
    switch (command) {
      case CommandKick(:final channel, :final nick):
        _people.removeWhere((it) => it.person.nick == nick);
        return [changed(ModelChangeMemberLeft(channel: channel, nick: nick))];
      case CommandSetMode(:final target, :final modes, args: [final nick]):
        final prefix = const {'o': '@', 'h': '%', 'v': '+'}[modes.substring(1)];
        final place = _people.indexWhere((it) => it.person.nick == nick);
        if (prefix == null || place < 0) return const [];
        final Member(:person, :prefixes) = _people[place];
        final others = prefixes.replaceAll(prefix, '');
        _people[place] = member(
          person,
          modes[0] == '+' ? '$prefix$others' : others,
        );
        return [
          changed(
            ModelChangeMemberChanged(channel: target, member: _people[place]),
          ),
        ];
      default:
        return const [];
    }
  }

  late final Session session;
  final List<Command> sent = [];
  List<ObbyEvent> Function(Command command) answers = (_) => const [];

  /// Without the ids, which differ each time.
  List<Map<String, Object?>> takeSent() {
    final all = [for (final command in sent) sentAs(command)];
    sent.clear();
    return all;
  }
}

/// Opens a sheet from a button, as the menu of a person does.
Future<void> openSheet(
  WidgetTester tester,
  FutureOr<void> Function(BuildContext context) open, {
  Look look = const Look(),
  ValueNotifier<bool>? hasOpener,
}) async {
  await openPane(
    tester,
    Scaffold(
      body: ValueListenableBuilder(
        valueListenable: hasOpener ?? ValueNotifier(true),
        builder: (_, hasOpener, _) => !hasOpener
            ? const SizedBox()
            : Builder(
                builder: (context) => TextButton(
                  onPressed: () => open(context),
                  child: const Text('open'),
                ),
              ),
      ),
    ),
    look: look,
  );
  await tester.tap(find.text('open'));
  await settle(tester);
}

Map<String, Object?> sentAs(Command command) => {
  ...command.toJson(),
  'id': null,
};
