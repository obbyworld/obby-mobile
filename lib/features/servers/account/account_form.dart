import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/refusal_text.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

const registration = 'draft/account-registration';
const recovery = 'draft/account-recovery';
const twoFactor = 'draft/account-2fa';

/// What the server says about the capability [name], or null without it.
Capability? capabilityOf(Session session, String name) =>
    session.state.value.caps.where((it) => it.name == name).firstOrNull;

/// Sends what the reader typed about their account, and waits for the answer.
mixin AccountRequests<T extends StatefulWidget> on SheetForm<T> {
  Session get session;

  String? failure;

  bool get isConnected =>
      session.state.value.phase == ConnectionPhase.registered;

  void connect() => session.connect();

  /// The answer that [isAnswer] looks for, or null with a [failure].
  Future<ObbyEvent?> ask(
    Command command,
    bool Function(ObbyEvent event) isAnswer,
  ) async {
    setState(() {
      isWaiting = true;
      failure = null;
    });
    ObbyEvent? answer;
    if (await _isConnected()) {
      session.awaitsAnswer = true;
      answer = await session.firstEvent(
        (event) => isAnswer(event) || _isRefusal(event),
        after: () => session.send(command),
      );
      if (answer != null) session.awaitsAnswer = false;
    }
    if (!mounted) return null;
    setState(() {
      isWaiting = false;
      failure = answer != null && isAnswer(answer)
          ? null
          : _failureOf(L10n.of(context), answer);
    });
    return failure == null ? answer : null;
  }

  /// The reader may have left to read their mail, and the server hung up. A new
  /// connection also brings no late answer.
  Future<bool> _isConnected() async =>
      isConnected && !session.awaitsAnswer ||
      await session.firstEvent(
            (event) => event is ObbyEventRegistered,
            after: connect,
          ) !=
          null;
}

bool _isRefusal(ObbyEvent event) => switch (event) {
  ObbyEventServerReply(severity: Severity.fail, :final command) => const {
    'REGISTER',
    'VERIFY',
    'RECOVER',
    'SETPASS',
    '2FA',
    'BOUNCER',
  }.contains(command),
  ObbyEventCommandRefused(:final command) => const {
    'register',
    'verify',
    'request_recovery',
    'confirm_recovery',
    'set_password',
    'manage_two_factor',
    'manage_bouncer',
  }.contains(command),
  _ => false,
};

String? _failureOf(L10n l10n, ObbyEvent? answer) => switch (answer) {
  null => l10n.accountNoAnswer,
  ObbyEventServerReply(:final code, :final text) => switch (code) {
    'BAD_ACCOUNT_NAME' ||
    'NEED_NICK' ||
    'ACCOUNT_NAME_MUST_BE_NICK' => l10n.accountBadNick,
    'ACCOUNT_EXISTS' || 'USERNAME_EXISTS' => l10n.accountExists,
    'BAD_PASSWORD' ||
    'WEAK_PASSWORD' ||
    'INVALID_PASSWORD' ||
    'UNACCEPTABLE_PASSWORD' => l10n.accountWeakPassword,
    'BAD_EMAIL' || 'UNACCEPTABLE_EMAIL' => l10n.accountBadEmail,
    'BAD_CODE' || 'INVALID_CODE' => l10n.accountBadCode,
    'CODE_EXPIRED' => l10n.accountCodeExpired,
    _ => l10n.accountRefused(shownName(text)),
  },
  ObbyEventCommandRefused(:final reason) => refusalText(reason, l10n),
  _ => null,
};
