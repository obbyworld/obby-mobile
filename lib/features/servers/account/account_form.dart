import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const registration = 'draft/account-registration';
const recovery = 'draft/account-recovery';
const twoFactor = 'draft/account-2fa';

/// What the server says about the capability [name], or null without it.
Capability? capabilityOf(Session session, String name) =>
    session.state.value.caps.where((it) => it.name == name).firstOrNull;

/// Sends what the reader typed about their account, and waits for the answer.
mixin AccountRequests<T extends StatefulWidget> on SheetForm<T> {
  static const _patience = Duration(seconds: 30);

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
      answer = await _first(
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
      await _first((event) => event is ObbyEventRegistered, after: connect) !=
          null;

  Future<ObbyEvent?> _first(
    bool Function(ObbyEvent event) test, {
    required VoidCallback after,
  }) async {
    final answer = Completer<ObbyEvent?>();
    void end([ObbyEvent? event]) {
      if (!answer.isCompleted) answer.complete(event);
    }

    final listening = session.events.expand((events) => events).listen((event) {
      if (test(event)) end(event);
    }, onDone: end);
    final patience = Timer(_patience, end);
    after();
    final event = await answer.future;
    patience.cancel();
    unawaited(listening.cancel());
    return event;
  }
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
  ObbyEventCommandRefused(:final reason) => switch (reason) {
    RefusalInsecureLink() => l10n.accountNotEncrypted,
    RefusalNotOffered() => l10n.accountNotOffered,
    RefusalDisconnected() => l10n.channelsNotConnected,
    RefusalInvalid() ||
    RefusalTooLong() ||
    RefusalUnknownBotCommand() ||
    RefusalBotOption() ||
    RefusalKeysUnavailable() => l10n.accountInvalid,
  },
  _ => null,
};

/// The column of a sheet about the account: its [children], what went wrong
/// and the button that sends it.
class AccountForm extends StatelessWidget {
  const new({
    required this.children,
    required this.action,
    required this.isWaiting,
    required this.failure,
    required this.onSubmit,
    this.others = const [],
    super.key,
  });

  final List<Widget> children;
  final String action;
  final bool isWaiting;
  final String? failure;

  /// Runs once every field is right.
  final VoidCallback onSubmit;

  /// More buttons, below the main one.
  final List<Widget> others;

  @override
  Widget build(BuildContext context) => Form(
    child: AutofillGroup(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            ...children,
            if (failure case final failure?)
              Semantics(
                liveRegion: true,
                child: Text(
                  failure,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: ObbyColors.of(context).danger),
                ),
              ),
            Builder(
              builder: (context) => FilledButton(
                onPressed: isWaiting
                    ? null
                    : () {
                        if (Form.of(context).validate()) onSubmit();
                      },
                child: Text(action, textAlign: .center),
              ),
            ),
            ...others,
          ],
        ),
      ),
    ),
  );
}
