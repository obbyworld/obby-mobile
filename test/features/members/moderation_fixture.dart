import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';

import 'members_fixture.dart';
import 'people.dart';

const unrealIsupport = {
  'PREFIX': '(qaohv)~&@%+',
  'EXTBAN': '~,acfijmnpqrtACFGMOST',
  'ACCOUNTEXTBAN': 'account,a',
};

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

ObbyEvent banned(List<String> masks) => ObbyEventMasksListed(
  channel: '#Tea',
  mode: 'b',
  masks: [for (final mask in masks) ListedMask(mask: mask)],
);

ObbyEvent changed(ModelChange change) => ObbyEventModelChanged(change: change);

/// A server that notes what we send. [answers] can change while it runs.
final class Moderated {
  new _();

  static Future<Moderated> start(
    WidgetTester tester, {
    List<Member>? people,
    Map<String, String> isupport = unrealIsupport,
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
      onSend: (command) {
        all.sent.add(command);
        return all.answers(command);
      },
    )).session;
    // The app reads who is here as soon as somebody opens the menu.
    all.session.membersOf('#tea').addListener(() {});
    await settle(tester);
    all.sent.clear();
    return all;
  }

  late final Session session;
  final List<Command> sent = [];
  List<ObbyEvent> Function(Command command) answers = (_) => const [];

  List<Map<String, Object?>> takeSent() {
    final all = [for (final command in sent) command.toJson()];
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
