@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/servers/bouncer/group_colour.dart';
import 'package:obby_mobile/features/servers/bouncer/network_form.dart';
import 'package:obby_mobile/features/servers/bouncer/network_list.dart';

import '../../app/golden_app.dart';
import '../../engine/connected_session.dart';
import 'sheet_pictures.dart';

const _fernwood = BouncerNetwork(
  id: '7',
  attributes: {
    'name': 'Fernwood',
    'host': 'irc.fernwood.example',
    'port': '6697',
    'nickname': 'maya',
    'state': 'connected',
  },
);

const List<BouncerNetwork> _networks = [
  _fernwood,
  BouncerNetwork(
    id: '8',
    attributes: {'host': 'irc.moss.example', 'state': 'connecting'},
  ),
  BouncerNetwork(
    id: '9',
    attributes: {
      'name': 'Birch',
      'host': 'irc.birch.example',
      'state': 'disconnected',
      'error': 'Failed to connect: connection refused',
    },
  ),
];

void main() {
  setUpAll(loadFonts);

  for (final (name, networks) in [
    ('networks', _networks),
    ('networks_none', const <BouncerNetwork>[]),
  ]) {
    compareSheet(
      name,
      title: 'Networks',
      sheet: (_) async => SizedBox(
        height: 500,
        child: NetworkList(
          networks: networks,
          isConnected: true,
          onOpen: (_) {},
          onEdit: (_) {},
          onAdd: () {},
        ),
      ),
      before: (tester) => tester.pump(const Duration(seconds: 3)),
    );
  }

  compareSheet(
    'network_form',
    title: 'Edit network',
    sheet: (tester) async {
      final (_, session) = await connectedSession(tester);
      return NetworkForm(
        session: session,
        isSecure: true,
        network: _fernwood,
        onDelete: () {},
      );
    },
  );

  compareSheet(
    'group_colour',
    title: 'Group colour',
    sheet: (_) async => GroupColour(ValueNotifier(0xff47eb99)),
  );
}
