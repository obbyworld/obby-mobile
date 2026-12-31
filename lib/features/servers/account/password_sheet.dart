import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Gives an account another password. With an [account] the reader forgot the
/// old one, and first proves that the account is theirs.
class PasswordSheet extends StatefulWidget {
  const new({required this.session, this.account, this.onReset, super.key});

  final Session session;
  final String? account;

  /// Hears the account and its new password after a reset.
  final void Function(String account, String password)? onReset;

  @override
  State<PasswordSheet> createState() => _PasswordSheetState();
}

enum _Step { account, code, password }

class _PasswordSheetState extends State<PasswordSheet>
    with SheetForm, AccountRequests {
  late final _account = TextEditingController(text: widget.account);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();

  /// Somebody else goes on with the connection.
  bool _isDone = false;
  late _Step _step = widget.account == null ? .password : .account;

  @override
  Session get session => widget.session;

  /// Nobody but a guest may ask for the password of another account.
  @override
  bool get isConnected =>
      super.isConnected &&
      (widget.account == null || session.state.value.me.account == null);

  @override
  void connect() =>
      widget.account == null ? session.connect() : session.recover();

  @override
  void initState() {
    super.initState();
    session.problem.addListener(_onProblem);
  }

  /// The strip below this sheet asks about the certificate.
  void _onProblem() {
    if (!isWaiting || session.problem.value is! UntrustedCertificate) return;
    _isDone = true;
    closeSheet();
  }

  @override
  void dispose() {
    session.problem.removeListener(_onProblem);
    if (!_isDone) session.giveUpLogin();
    _account.dispose();
    _code.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final answer = await switch (_step) {
      .account => ask(
        CommandRequestRecovery(account: _account.text),
        (event) => _updateOf(event) is AccountUpdateRecoveryCodeSent,
      ),
      .code => ask(
        CommandConfirmRecovery(account: _account.text, code: _code.text),
        (event) => _updateOf(event) is AccountUpdateRecoveryVerified,
      ),
      .password => ask(
        CommandSetPassword(password: _password.text),
        (event) => _updateOf(event) is AccountUpdatePasswordChanged,
      ),
    };
    if (answer == null || !mounted) return;
    switch (_step) {
      case .account:
        setState(() => _step = .code);
      case .code:
        setState(() => _step = .password);
      case .password:
        _isDone = true;
        closeSheet();
        if (widget.account != null) {
          widget.onReset?.call(_account.text, _password.text);
        }
    }
  }

  static AccountUpdate? _updateOf(ObbyEvent event) =>
      event is ObbyEventAccount ? event.update : null;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final hint = Theme.of(context).textTheme.bodySmall;
    return SheetColumn(
      key: ValueKey(_step),
      action: switch (_step) {
        .account => l10n.accountSendCode,
        .code => l10n.accountVerify,
        .password => l10n.accountSetPassword,
      },
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: () => unawaited(_submit()),
      others: [
        if (_step == .code)
          TextButton(
            onPressed: isWaiting
                ? null
                : () => setState(() {
                    _step = .account;
                    failure = null;
                  }),
            child: Text(l10n.accountBack),
          ),
      ],
      children: switch (_step) {
        .account => [
          Text(l10n.accountForgotHelp),
          NetworkField(
            _account,
            label: l10n.serverAccount,
            autofillHint: AutofillHints.username,
            validator: (account) =>
                account!.isEmpty ? l10n.accountNameRequired : null,
          ),
        ],
        .code => [
          Text(l10n.accountCodeSent),
          Text(l10n.accountCodeMissing, style: hint),
          CodeField(_code),
        ],
        .password => [
          Text(l10n.accountPasswordSignsOut, style: hint),
          PasswordField(
            _password,
            label: l10n.accountNewPassword,
            isNew: true,
            validator: (password) =>
                password!.length < 3 ? l10n.accountWeakPassword : null,
          ),
          PasswordField(
            _again,
            label: l10n.accountConfirmPassword,
            isNew: true,
            validator: (again) =>
                again == _password.text ? null : l10n.accountPasswordsDiffer,
          ),
        ],
      },
    );
  }
}
