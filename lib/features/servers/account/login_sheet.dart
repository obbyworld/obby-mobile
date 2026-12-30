import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/features/servers/account/login_failure.dart';
import 'package:obby_mobile/features/servers/form_fields.dart';
import 'package:obby_mobile/features/servers/history_choice.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Logs in to an account, and stays until the server let us in.
class LoginSheet extends StatefulWidget {
  const new({
    required this.session,
    required this.values,
    required this.secrets,
    required this.history,
    required this.isSecure,
    required this.onForgotPassword,
    super.key,
  });

  final Session session;
  final ValueStore values;
  final SecretStore secrets;
  final HistoryReader history;
  final bool isSecure;

  /// Hears the account name that the reader typed.
  final ValueChanged<String> onForgotPassword;

  @override
  State<LoginSheet> createState() => _LoginSheetState();
}

enum _Step { account, serverPassword, code }

class _LoginSheetState extends State<LoginSheet> {
  late final _account = TextEditingController(
    text: _savedAccount.isEmpty ? _of(Setting.nick).value : _savedAccount,
  );
  final _password = TextEditingController();
  final _code = TextEditingController();
  late final StreamSubscription<void> _events;
  late _Step _step;
  bool _isWaiting = false;
  String? _failure;

  Session get _session => widget.session;
  String get _savedAccount => _of(Setting.account).value;

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      widget.values.of(setting, server: _session.server);

  @override
  void initState() {
    super.initState();
    _events = _session.events.expand((events) => events).listen((event) {
      if (!mounted || !_isWaiting) return;
      if (event is ObbyEventRegistered) Navigator.pop(context);
    });
    _session.problem.addListener(_onProblem);
    _step = switch (_session.problem.value) {
      LoginStepNeeded() || LoginFailed(reason: .codeRejected) => .code,
      LoginFailed(reason: .serverPasswordRejected) => .serverPassword,
      PasswordMissing() when _savedAccount.isEmpty => .serverPassword,
      _ => .account,
    };
    if (_session.problem.value case LoginFailed(reason: .codeRejected)) {
      _connect();
    }
  }

  @override
  void dispose() {
    _session.problem.removeListener(_onProblem);
    unawaited(_events.cancel());
    _account.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  void _connect({bool takesHistory = false}) {
    _isWaiting = true;
    _session.connect(takesHistory: takesHistory);
  }

  /// A guest always takes the chats along.
  Future<bool?> _askForHistory() {
    if (_step != .account || _savedAccount.isEmpty) {
      return Future.syncValue(false);
    }
    final (:address, login: _, :bouncerNetwork) = networkOf(
      widget.values,
      _session.server,
    );
    return askToMoveHistory(
      context,
      _session.server,
      (address: address, login: _account.text, bouncerNetwork: bouncerNetwork),
      values: widget.values,
      history: widget.history,
    );
  }

  void _onProblem() {
    final problem = _session.problem.value;
    if (!_isWaiting || problem == null) return;
    final l10n = L10n.of(context);
    switch (problem) {
      case Unreachable() || BadAddress() || UntrustedCertificate():
        Navigator.pop(context);
      case LoginStepNeeded():
        setState(() {
          _step = .code;
          _isWaiting = false;
        });
      case LoginFailed(reason: .codeRejected):
        setState(() {
          _failure = loginFailure(l10n, .codeRejected);
          _code.clear();
          _connect();
        });
      case LoginFailed(:final reason):
        setState(() {
          _step = reason == .serverPasswordRejected
              ? .serverPassword
              : .account;
          _failure = loginFailure(l10n, reason);
          _isWaiting = false;
          _password.clear();
        });
      case PasswordMissing(:final reason):
        setState(() {
          _step = .serverPassword;
          _failure = switch (reason) {
            .lost => l10n.loginServerPasswordWrong,
            .unavailable => l10n.channelsPasswordUnreadable,
          };
          _isWaiting = false;
          _password.clear();
        });
    }
  }

  Future<void> _submit() async {
    if (_step == .code) {
      _session.send(
        CommandAnswerLogin(answer: LoginAnswerCode(code: _code.text)),
      );
      return setState(() {
        _isWaiting = true;
        _failure = null;
      });
    }
    if (!widget.isSecure && !await askToSendPlain(context)) return;
    if (!mounted) return;
    final takesHistory = await _askForHistory();
    if (takesHistory == null || !mounted) return;
    setState(() {
      _isWaiting = true;
      _failure = null;
    });
    try {
      await switch (_step) {
        .account || .code => saveLogin(
          _session.server,
          account: _account.text,
          password: _password.text,
          values: widget.values,
          secrets: widget.secrets,
        ),
        .serverPassword => widget.secrets.save(
          SecretId(_session.server, .serverPassword),
          Secret(_password.text),
          replaceLost: true,
        ),
      };
    } on SecretException {
      if (!mounted) return;
      return setState(() {
        _isWaiting = false;
        _failure = L10n.of(context).serverNotSaved;
      });
    }
    if (!mounted) return;
    if (!widget.isSecure) _of(Setting.allowsPlainText).value = true;
    _connect(takesHistory: takesHistory);
  }

  Future<void> _goOnAsGuest() async {
    Navigator.pop(context);
    _of(Setting.account).value = '';
    _session.connect();
    try {
      await widget.secrets.delete(SecretId(_session.server, .accountPassword));
    } on SecretException {
      // Without an account nothing reads it, and a new one replaces it.
    }
  }

  void _cancelCode() {
    _isWaiting = false;
    Navigator.pop(context);
    _session.send(const CommandAnswerLogin(answer: LoginAnswerCancel()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return AccountForm(
      key: ValueKey(_step),
      action: _step == .code ? l10n.accountVerify : l10n.loginLogIn,
      isWaiting: _isWaiting,
      failure: _failure,
      onSubmit: () => unawaited(_submit()),
      others: [
        if (_step == .code)
          TextButton(onPressed: _cancelCode, child: Text(l10n.cancel)),
        if (_step == .account)
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              widget.onForgotPassword(_account.text);
            },
            child: Text(l10n.accountForgot),
          ),
        if (_step == .account && _savedAccount.isNotEmpty)
          TextButton(
            onPressed: () => unawaited(_goOnAsGuest()),
            child: Text(l10n.loginAsGuest),
          ),
      ],
      children: switch (_step) {
        .account => [
          NetworkField(
            _account,
            label: l10n.serverAccount,
            autofillHint: AutofillHints.username,
            validator: (account) =>
                account!.isEmpty ? l10n.accountNameRequired : null,
          ),
          PasswordField(_password, label: l10n.serverPassword),
        ],
        .serverPassword => [
          PasswordField(_password, label: l10n.serverServerPassword),
        ],
        .code => [Text(l10n.loginCode), CodeField(_code)],
      },
    );
  }
}
