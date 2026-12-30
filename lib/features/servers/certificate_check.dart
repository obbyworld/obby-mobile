import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows a certificate that the system does not trust, for the reader to
/// compare.
class CertificateCheck extends StatelessWidget {
  const new(
    this.certificate, {
    required this.host,
    required this.hasChanged,
    required this.onTrust,
    super.key,
  });

  final UntrustedCertificate certificate;
  final String host;

  /// Whether the reader accepted another one before.
  final bool hasChanged;
  final VoidCallback onTrust;

  String get _fingerprint =>
      RegExp('.{2}')
          .allMatches(certificate.fingerprint.toUpperCase())
          .map((pair) => pair[0])
          .join(':');

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final dates = MaterialLocalizations.of(context);
    final UntrustedCertificate(:validFrom, :validUntil) = certificate;
    final now = DateTime.now();
    final isInTime = now.isAfter(validFrom) && now.isBefore(validUntil);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            hasChanged
                ? l10n.certificateChanged(host)
                : l10n.certificateUnknown(host),
          ),
          Material(
            color: colors.pane,
            borderRadius: BorderRadius.circular(ObbyRadius.control),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.certificateFingerprint,
                          style: text.labelSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.certificateCopy,
                        icon: const Icon(Icons.copy_rounded, size: 20),
                        onPressed: () => unawaited(
                          Clipboard.setData(ClipboardData(text: _fingerprint)),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    // A line may only end between two bytes.
                    _fingerprint.replaceAll(':', ':\u200b'),
                    textDirection: TextDirection.ltr,
                    style: text.bodyMedium!.mono,
                  ),
                ],
              ),
            ),
          ),
          for (final (label, value, color) in [
            (l10n.certificateSubject, shownName(certificate.subject), null),
            (l10n.certificateIssuer, shownName(certificate.issuer), null),
            (
              l10n.certificateValid,
              '${dates.formatCompactDate(validFrom)} – '
                  '${dates.formatCompactDate(validUntil)}',
              isInTime ? null : colors.danger,
            ),
          ])
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.labelSmall),
                Text(value, style: text.bodyMedium!.copyWith(color: color)),
              ],
            ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              onTrust();
            },
            child: Text(l10n.certificateTrust),
          ),
        ],
      ),
    );
  }
}
