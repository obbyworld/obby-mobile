import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Makes our nick an account, with a code from an email where the server
/// wants one.
class RegisterSheet extends StatefulWidget {
  const new({required this.session, required this.values, super.key});

  final Session session;
  final ValueStore values;

  @override
  State<RegisterSheet> createState() => _RegisterSheetState();
}

class _RegisterSheetState extends State<RegisterSheet>
    with SheetForm, AccountRequests {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  late final ValueNotifier<String> _unverified = widget.values.of(
    Setting.unverifiedAccount,
    server: session.server,
  );

  @override
  Session get session => widget.session;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  /// The reader went back to the form while a code is on its way.
  bool _isChanging = false;

  bool get _needsEmail =>
      capabilityOf(
        session,
        registration,
      )?.value?.split(',').contains('email-required') ??
      false;

  Future<void> _register() async {
    final email = _email.text;
    final answer = await ask(
      CommandRegister(
        registration: Registration(
          email: email.isEmpty ? null : email,
          password: _password.text,
        ),
      ),
      (event) => switch (event) {
        ObbyEventAccount(
          update: AccountUpdateRegistered() ||
              AccountUpdateVerificationRequired(),
        ) =>
          true,
        _ => false,
      },
    );
    if (!mounted) return;
    if (answer case ObbyEventAccount(update: AccountUpdateRegistered())) {
      closeSheet();
    } else if (answer != null) {
      setState(() => _isChanging = false);
    }
  }

  void _change() => setState(() {
    _isChanging = !_isChanging;
    failure = null;
  });

  Future<void> _verify() async {
    final answer = await ask(
      CommandVerify(account: _unverified.value, code: _code.text),
      (event) =>
          event is ObbyEventAccount && event.update is AccountUpdateVerified,
    );
    if (answer != null && mounted) closeSheet();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return ValueListenableBuilder(
      valueListenable: _unverified,
      builder: (context, unverified, _) => unverified.isEmpty || _isChanging
          ? SheetColumn(
              key: const ValueKey(false),
              action: l10n.accountRegister,
              isWaiting: isWaiting,
              failure: failure,
              onSubmit: () => unawaited(_register()),
              others: [
                if (_isChanging)
                  TextButton(
                    onPressed: isWaiting ? null : _change,
                    child: Text(l10n.accountEnterCode),
                  ),
              ],
              children: [
                Text(
                  l10n.accountRegisterNick(
                    shownName(session.state.value.me.nick),
                  ),
                ),
                if (_needsEmail)
                  NetworkField(
                    _email,
                    label: l10n.accountEmail,
                    keyboardType: TextInputType.emailAddress,
                    autofillHint: AutofillHints.email,
                    validator: (email) =>
                        email!.contains('@') ? null : l10n.accountBadEmail,
                  ),
                PasswordField(
                  _password,
                  label: l10n.serverPassword,
                  isNew: true,
                ),
              ],
            )
          : SheetColumn(
              key: const ValueKey(true),
              action: l10n.accountVerify,
              isWaiting: isWaiting,
              failure: failure,
              onSubmit: () => unawaited(_verify()),
              others: [
                TextButton(
                  onPressed: isWaiting ? null : _change,
                  child: Text(l10n.accountBack),
                ),
              ],
              children: [Text(l10n.accountCodeSent), CodeField(_code)],
            ),
    );
  }
}
