import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/net/sign_in.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/features/servers/account/login_failure.dart';
import 'package:obby_mobile/features/servers/history_choice.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Logs in to an account, and stays until the server let us in.
class LoginSheet extends StatefulWidget {
  const new({
    required this.session,
    required this.values,
    required this.secrets,
    required this.history,
    required this.isSecure,
    required this.onForgotPassword,
    required this.onSignIn,
    super.key,
  });

  final Session session;
  final ValueStore values;
  final SecretStore secrets;
  final HistoryReader history;
  final bool isSecure;

  /// Hears the account name that the reader typed.
  final ValueChanged<String> onForgotPassword;

  /// Lets the reader sign in at a provider, and gives back its token.
  final Future<Secret> Function(SignInProvider provider) onSignIn;

  @override
  State<LoginSheet> createState() => _LoginSheetState();
}

enum _Step { account, provider, serverPassword, code }

class _LoginSheetState extends State<LoginSheet> with SheetForm {
  late final _account = TextEditingController(
    text: _session.account.isEmpty ? _of(Setting.nick).value : _session.account,
  );
  final _password = TextEditingController();
  final _code = TextEditingController();
  late final _issuer = TextEditingController(
    text: _of(Setting.tokenIssuer).value,
  );
  late final _clientId = TextEditingController(
    text: _of(Setting.tokenClientId).value,
  );
  late final _scopes = TextEditingController(
    text: _of(Setting.tokenScopes).value,
  );
  late final _provider = TextEditingController(
    text: _of(Setting.tokenProvider).value,
  );
  late final StreamSubscription<void> _events;
  late _Step _step;

  /// The server has our login, and we wait for what it says.
  bool _isLoggingIn = false;

  /// The reader chose how to go on.
  bool _isDone = false;
  String? _failure;

  late bool _usesToken = _of(Setting.usesToken).value;
  _Step get _loginStep => _usesToken ? .provider : .account;

  Session get _session => widget.session;
  String get _savedAccount => _of(Setting.account).value;

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      widget.values.of(setting, server: _session.server);

  @override
  void initState() {
    super.initState();
    _events = _session.events.expand((events) => events).listen((event) {
      if (!mounted || !_isLoggingIn) return;
      if (event is ObbyEventRegistered) _end(isLoggedIn: true);
    });
    _session.problem.addListener(_onProblem);
    _step = switch (_session.problem.value) {
      LoginStepNeeded() || LoginFailed(reason: .codeRejected) => .code,
      LoginFailed(reason: .serverPasswordRejected) => .serverPassword,
      PasswordMissing() when _savedAccount.isEmpty => .serverPassword,
      _ => _loginStep,
    };
    if (_session.problem.value case LoginFailed(reason: .codeRejected)) {
      _connect();
    }
  }

  @override
  void dispose() {
    if (!_isDone) {
      switch (_session.problem.value) {
        case LoginFailed() || LoginStepNeeded():
          _session.giveUpLogin();
        case Unreachable() ||
            BadAddress() ||
            UntrustedCertificate() ||
            PasswordMissing() ||
            NetworkGone() ||
            null:
      }
    }
    _session.problem.removeListener(_onProblem);
    unawaited(_events.cancel());
    _account.dispose();
    _password.dispose();
    _code.dispose();
    _issuer.dispose();
    _clientId.dispose();
    _scopes.dispose();
    _provider.dispose();
    super.dispose();
  }

  /// Hears nothing more, and closes.
  void _end({required bool isLoggedIn}) {
    _isLoggingIn = false;
    closeSheet(isLoggedIn);
  }

  void _connect() {
    _isLoggingIn = true;
    _session.connect();
  }

  /// A guest always takes the chats along.
  Future<bool?> _askForHistory() async {
    final server = _session.server;
    NetworkKey change(NetworkKey from) => (
      address: from.address,
      login: _account.text,
      bouncerNetwork: from.bouncerNetwork,
    );
    if (_savedAccount.isEmpty) {
      return await canTakeHistory(
        server,
        change(networkOf(widget.values, server)),
        values: widget.values,
        history: widget.history,
      );
    }
    final moves = await askToMoveHistory(
      context,
      server,
      change,
      values: widget.values,
      history: widget.history,
    );
    return moves?.isNotEmpty;
  }

  void _onProblem() {
    final problem = _session.problem.value;
    if (!_isLoggingIn || problem == null) return;
    final l10n = L10n.of(context);
    switch (problem) {
      case Unreachable() ||
          BadAddress() ||
          UntrustedCertificate() ||
          NetworkGone():
        _end(isLoggedIn: false);
      case LoginStepNeeded():
        setState(() {
          _step = .code;
          _isLoggingIn = false;
        });
      case LoginFailed(reason: .codeRejected):
        setState(() {
          _failure = loginFailure(l10n, .codeRejected, usesToken: _usesToken);
          _code.clear();
          _connect();
        });
      case LoginFailed(:final reason):
        setState(() {
          _step = reason == .serverPasswordRejected
              ? .serverPassword
              : _loginStep;
          _failure = loginFailure(l10n, reason, usesToken: _usesToken);
          _isLoggingIn = false;
          _password.clear();
        });
      case PasswordMissing(:final reason):
        setState(() {
          _step = .serverPassword;
          _failure = switch (reason) {
            .lost => l10n.loginServerPasswordWrong,
            .unavailable => l10n.channelsPasswordUnreadable,
          };
          _isLoggingIn = false;
          _password.clear();
        });
    }
  }

  Future<void> _submit() async {
    if (_step != .code) return await once(_submitLogin);
    _session.send(
      CommandAnswerLogin(answer: LoginAnswerCode(code: _code.text)),
    );
    setState(() {
      _isLoggingIn = true;
      _failure = null;
    });
  }

  Future<void> _submitLogin() async {
    if (!widget.isSecure && !await askToSendPlain(context)) return;
    if (!mounted) return;
    if (_step == .serverPassword) return await _saveServerPassword();
    if (_step == .provider) return await _signIn();
    final takesHistory = await _askForHistory();
    if (takesHistory == null || !mounted) return;
    if (!widget.isSecure) _of(Setting.allowsPlainText).value = true;
    setState(() {
      _isLoggingIn = true;
      _failure = null;
    });
    _session.logIn(
      account: _account.text,
      password: _password.text,
      takesHistory: takesHistory,
    );
  }

  Future<void> _signIn() async {
    final provider = (
      issuer: _issuer.text,
      clientId: _clientId.text,
      scopes: _scopes.text,
      isOpaque: _provider.text.isNotEmpty,
    );
    setState(() => _failure = null);
    Secret? token;
    SignInFailure? failure;
    try {
      token = await widget.onSignIn(provider);
    } on SignInException catch (error) {
      failure = error.failure;
    }
    if (!mounted) return;
    final l10n = L10n.of(context);
    setState(() {
      _isLoggingIn = token != null;
      _failure = switch (failure) {
        .unreachable => l10n.signInUnreachable,
        .noProvider => l10n.signInNoProvider,
        .refused => l10n.signInRefused,
        .cancelled || null => null,
      };
    });
    if (token == null) return;
    if (!widget.isSecure) _of(Setting.allowsPlainText).value = true;
    _session.signIn((
      secret: token,
      issuer: provider.issuer,
      clientId: provider.clientId,
      scopes: provider.scopes,
      provider: _provider.text,
    ));
  }

  /// A server that is not connected has not told us what it takes.
  bool get _takesTokens {
    final ClientState(:phase) = _session.state.value;
    return phase != ConnectionPhase.registered ||
        (capabilityOf(_session, 'sasl')?.value ?? '').contains('BEARER');
  }

  void _setUsesToken(bool usesToken) => setState(() {
    _usesToken = usesToken;
    _step = _loginStep;
    _failure = null;
  });

  Future<void> _saveServerPassword() async {
    setState(() => _failure = null);
    try {
      await widget.secrets.save(
        _secret(.serverPassword),
        Secret(_password.text),
        replaceLost: true,
      );
    } on SecretException {
      if (!mounted) return;
      return setState(() => _failure = L10n.of(context).serverNotSaved);
    }
    if (!mounted) return;
    if (!widget.isSecure) _of(Setting.allowsPlainText).value = true;
    setState(_connect);
  }

  SecretId _secret(SecretKind kind) =>
      secretOf(widget.values, _session.server, kind);

  Future<void> _goOnAsGuest() async {
    _isDone = true;
    Navigator.pop(context);
    _session.goOnAsGuest();
    try {
      await widget.secrets.delete(_secret(.accountPassword));
      await widget.secrets.delete(_secret(.oauthToken));
    } on SecretException {
      // Without an account nothing reads it, and a new one replaces it.
    }
  }

  void _cancelCode() {
    _isLoggingIn = false;
    Navigator.pop(context);
    _session.send(const CommandAnswerLogin(answer: LoginAnswerCancel()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return SheetColumn(
      key: ValueKey(_step),
      action: switch (_step) {
        .code => l10n.accountVerify,
        .provider => l10n.signIn,
        .account || .serverPassword => l10n.loginLogIn,
      },
      isWaiting: _isLoggingIn || isWaiting,
      failure: _failure,
      onSubmit: () => unawaited(_submit()),
      others: [
        if (_step == .code)
          TextButton(onPressed: _cancelCode, child: Text(l10n.cancel)),
        if (_step == .account)
          TextButton(
            onPressed: () {
              _isDone = true;
              Navigator.pop(context);
              widget.onForgotPassword(_account.text);
            },
            child: Text(l10n.accountForgot),
          ),
        if (_step == .account && _takesTokens)
          TextButton(
            onPressed: () => _setUsesToken(true),
            child: Text(l10n.signInUseProvider),
          ),
        if (_step == .provider)
          TextButton(
            onPressed: () => _setUsesToken(false),
            child: Text(l10n.signInUsePassword),
          ),
        if (_step == _loginStep && _session.account.isNotEmpty)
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
        .provider => _providerFields(l10n),
        .serverPassword => [
          PasswordField(_password, label: l10n.serverServerPassword),
        ],
        .code => [Text(l10n.loginCode), CodeField(_code)],
      },
    );
  }

  List<Widget> _providerFields(L10n l10n) => [
    NetworkField(
      _issuer,
      label: l10n.signInIssuer,
      hint: 'https://id.example.org',
      keyboardType: TextInputType.url,
      validator: (issuer) =>
          issuer!.startsWith('https://') ? null : l10n.signInIssuerWrong,
    ),
    NetworkField(
      _clientId,
      label: l10n.signInClientId,
      validator: (id) => id!.isEmpty ? l10n.signInClientIdRequired : null,
    ),
    SelectableText(l10n.signInCallback(signInCallback)),
    LabeledField(_scopes, label: l10n.signInScopes),
    NetworkField(
      _provider,
      label: l10n.signInServerProvider,
      helper: l10n.signInServerProviderHelp,
    ),
  ];
}
