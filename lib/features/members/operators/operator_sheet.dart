import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Makes the reader an operator until the connection ends. We save neither the
/// name nor the password.
void showOperatorSheet(BuildContext context, Session session) => unawaited(
  showObbySheet<void>(
    context,
    title: L10n.of(context).operatorLogIn,
    child: _OperatorForm(session),
  ),
);

class _OperatorForm extends StatefulWidget {
  const new(this.session);

  final Session session;

  @override
  State<_OperatorForm> createState() => _OperatorFormState();
}

class _OperatorFormState extends State<_OperatorForm> with SheetForm, Asks {
  final _name = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _logIn() async {
    final isIn = await attempt(
      () => widget.session.logInAsOperator(_name.text, _password.text),
    );
    if (!mounted) return;
    isIn ? closeSheet() : _password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    if (widget.session.isEncrypted == false) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: FailureText(l10n.operatorNeedsEncryption),
      );
    }
    return SheetColumn(
      action: l10n.loginLogIn,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _logIn,
      children: [
        NetworkField(
          _name,
          label: l10n.operatorName,
          autofocus: true,
          validator: (name) => name!.isEmpty ? l10n.operatorNameRequired : null,
        ),
        PasswordField(_password, label: l10n.serverPassword, isKept: false),
      ],
    );
  }
}
