@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/features/servers/certificate_check.dart';
import 'package:obby_mobile/features/servers/remove_server.dart';
import 'package:obby_mobile/features/servers/server_form.dart';

import '../../app/golden_app.dart';
import '../../engine/engine_fixture.dart';
import 'sheet_pictures.dart';

void main() {
  setUpAll(loadFonts);

  compareSheet(
    'certificate',
    title: 'Check the certificate',
    sheet: (_) async => CertificateCheck(
      UntrustedCertificate(
        id: '',
        fingerprint: '3f9a0c7be1' * 6 + '02d4',
        subject: '/CN=irc.fernwood.example',
        issuer: '/CN=Fernwood Local Authority',
        validFrom: DateTime(2020),
        validUntil: DateTime(2024, 6),
      ),
      host: 'irc.fernwood.example',
      hasChanged: true,
      onTrust: () {},
    ),
  );

  compareSheet(
    'edit',
    title: 'Edit connection',
    sheet: (_) async {
      final phone = await Phone.start()
        ..addServer('one', port: 6667, nick: 'maya');
      return ServerForm(
        values: phone.values,
        secrets: () => phone.secrets,
        saved: (id: 'one', hasServerPassword: true, history: phone.disk.read),
        onSaved: (_, {required takesHistory}) {},
      );
    },
  );

  compareSheet(
    'link',
    title: 'Add Server',
    sheet: (_) async {
      final phone = await Phone.start();
      return ServerForm(
        values: phone.values,
        secrets: () => phone.secrets,
        link:
            ChatLink.parse(
                  'irc://maya:open@irc.fernwood.example/#tea,#announcements,#design',
                )!
                as ServerLink,
        onSaved: (_, {required takesHistory}) {},
      );
    },
  );

  compareSheet(
    'remove',
    title: 'Remove Fernwood?',
    sheet: (_) async => RemoveServer(
      hasHistory: true,
      action: 'Remove server',
      onRemove: ({required keepsHistory}) async => true,
    ),
  );
}
