@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/features/servers/certificate_check.dart';

import '../../app/golden_app.dart';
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
}
