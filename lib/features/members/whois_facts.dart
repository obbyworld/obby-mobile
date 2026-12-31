import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/members/member_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/copy_button.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The channel in an entry such as `@#tea`, which starts with the marks of the
/// ranks that somebody has there. A `&` can be such a mark, and it can start a
/// name.
String channelIn(
  String entry, {
  required String marks,
  required bool Function(String name) isChannel,
}) {
  // A server marks a channel that others cannot see.
  final ranks = '$marks?!*';
  var channel = entry;
  for (var at = 0; at < entry.length; at++) {
    final rest = entry.substring(at);
    if (isChannel(rest)) channel = rest;
    if (!ranks.contains(entry[at])) break;
  }
  return channel;
}

/// Short enough to read at a glance, as in `5m`.
String idleText(int seconds) => switch (Duration(seconds: seconds)) {
  final idle when idle.inDays > 0 => '${idle.inDays}d',
  final idle when idle.inHours > 0 => '${idle.inHours}h',
  final idle when idle.inMinutes > 0 => '${idle.inMinutes}m',
  _ => '${seconds}s',
};

/// What the server says of a person, wherever they are connected.
class PersonFacts extends StatelessWidget {
  const new({
    required this.person,
    required this.whois,
    required this.pronouns,
    super.key,
  });

  final Person? person;
  final Whois? whois;
  final String? pronouns;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final username = whois?.username ?? person?.username;
    final host = whois?.host ?? person?.host;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fact(l10n.personPronouns, pronouns),
        _Fact(l10n.personRealname, whois?.realname ?? person?.realname),
        _Fact(l10n.personAccount, whois?.account ?? person?.account),
        _Fact(l10n.chatOperator, whois?.operator),
        _Fact(l10n.personHost, [?username, ?host].join('@'), isCode: true),
        _Fact(
          l10n.personServer,
          [?whois?.server, ?whois?.serverInfo].join(' · '),
        ),
        _Fact(l10n.personModes, whois?.modes),
        // Those that we may see have a part of their own.
        if (whois case Whois(sessionCount: final count?, :final sessions)
            when count > max(1, sessions.length))
          _Fact(l10n.personSessions, '$count'),
        _Fact(l10n.personGroups, whois?.securityGroups.join(', ')),
        for (final note in whois?.notes ?? const <String>[]) _Fact(null, note),
      ],
    );
  }
}

/// One of their connections. Most servers show it only to themselves and to
/// operators.
class SessionFacts extends StatelessWidget {
  const new(this.session, {required this.number, super.key});

  final WhoisSession session;

  /// Null when there is only one.
  final int? number;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final material = MaterialLocalizations.of(context);
    final WhoisSession(:signonMs, :idleS, :country, :countryCode) = session;
    final signedOn = signonMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(signonMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FactsTitle(
            number == null
                ? l10n.personConnection
                : '${l10n.personSession} $number',
          ),
        ),
        _Fact(l10n.personSecure, switch (session.encryption) {
          LinkEncryptionEncrypted(:final text) => text,
          LinkEncryptionPlain() => l10n.chatNotEncrypted,
          LinkEncryptionUnknown() => null,
        }),
        _Fact(l10n.personCertificate, session.certificate, isCode: true),
        _Fact(l10n.personHostname, session.host, isCode: true),
        _Fact(l10n.personIp, session.ip, isCode: true),
        _Fact(l10n.personCountry, country ?? countryCode),
        _Fact(l10n.personNetwork, session.network),
        _Fact(l10n.personIdle, idleS == null ? null : idleText(idleS)),
        _Fact(
          l10n.personSignedOn,
          signedOn == null
              ? null
              : '${material.formatMediumDate(signedOn)}, '
                    '${TimeOfDay.fromDateTime(signedOn).format(context)}',
        ),
      ],
    );
  }
}

class FactsTitle extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

/// Shows nothing when the server did not say it.
class _Fact extends StatelessWidget {
  const new(this.label, this.value, {this.isCode = false});

  final String? label;
  final String? value;

  /// Whether it is for a machine, so the reader may want to copy it.
  final bool isCode;

  @override
  Widget build(BuildContext context) {
    final value = shownStatus(this.value ?? '');
    if (value.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 4, isCode ? 4 : 16, 4),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label case final label?)
                    Text(label, style: text.bodySmall),
                  Text(
                    value,
                    textDirection: directionOfText(value),
                    textAlign: sideOf(context),
                    style: isCode ? text.bodyMedium!.mono : text.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          if (isCode) CopyButton(value),
        ],
      ),
    );
  }
}
