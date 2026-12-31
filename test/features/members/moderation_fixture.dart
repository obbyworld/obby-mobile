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
  new _();

  static Future<Moderated> start(
    WidgetTester tester, {
    List<Member>? people,
    Map<String, String> isupport = const {'PREFIX': '(qaohv)~&@%+'},
    List<TargetSummary> targets = const [],
    List<String> caps = const ['draft/metadata-2'],
    String? account,
    List<NamedMode> offeredModes = const [],
  }) async {
    final all = Moderated._();
    all.session = (await serverWith(
      tester,
      people ?? teaRoom,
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
