import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/privacy/hidden_from_capture.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

InputDecoration _decoration(
  BuildContext context, {
  required String label,
  String? hint,
  String? helper,
  Widget? button,
  Color? fillColor,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  helperText: helper,
  helperMaxLines: 5,
  errorMaxLines: 5,
  suffixIcon: button,
  fillColor: fillColor ?? ObbyColors.of(context).pane,
  // The label stays inside of the field.
  border: UnderlineInputBorder(
    borderRadius: BorderRadius.circular(ObbyRadius.control),
    borderSide: BorderSide.none,
  ),
);

/// Names and addresses read from the left in every language, on the side where
/// the rest of the page begins.
TextAlign technicalAlign(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl ? .right : .left;

/// Lets the done key of the last text field in a form do what its button does.
class SubmitFromKeyboard extends InheritedWidget {
  const new({
    required this.last,
    required this.onDone,
    required super.child,
    super.key,
  });

  /// Null where the key submits nothing.
  final Widget? last;
  final VoidCallback onDone;

  static bool isTextField(Widget widget) =>
      widget is LabeledField ||
      widget is NetworkField ||
      widget is PasswordField ||
      widget is CodeField;

  /// What the done key of [field] does, or null when another field comes next.
  static ValueChanged<String>? from(BuildContext context, Widget field) {
    final form = context
        .dependOnInheritedWidgetOfExactType<SubmitFromKeyboard>();
    if (form == null || !identical(form.last, field)) return null;
    return (_) => form.onDone();
  }

  @override
  bool updateShouldNotify(SubmitFromKeyboard old) =>
      last != old.last || onDone != old.onDone;
}

/// A field for words.
class LabeledField extends StatelessWidget {
  const new(this.controller, {required this.label, super.key});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    final onDone = SubmitFromKeyboard.from(context, this);
    return TextFormField(
      controller: controller,
      textInputAction: onDone == null ? .next : .done,
      onFieldSubmitted: onDone,
      decoration: _decoration(context, label: label),
    );
  }
}

/// A field for what goes to a server as it is, such as a nick. It has no
/// spaces.
class NetworkField extends StatelessWidget {
  const new(
    this.controller, {
    required this.label,
    this.hint,
    this.helper,
    this.autofocus = false,
    this.keyboardType,
    this.autofillHint,
    this.inputFormatters = const [],
    this.onChanged,
    this.validator,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final bool autofocus;
  final TextInputType? keyboardType;
  final String? autofillHint;
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    final onDone = SubmitFromKeyboard.from(context, this);
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      keyboardType: keyboardType,
      textInputAction: onDone == null ? .next : .done,
      onFieldSubmitted: onDone,
      autofillHints: [?autofillHint],
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'[\s\x00-\x1f\x7f]')),
        ...inputFormatters,
      ],
      style: Theme.of(context).textTheme.bodyLarge!.mono,
      textDirection: TextDirection.ltr,
      textAlign: technicalAlign(context),
      onChanged: onChanged,
      validator: validator,
      decoration: _decoration(
        context,
        label: label,
        hint: hint,
        helper: helper,
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const new(
    this.controller, {
    required this.label,
    this.helper,
    this.isNew = false,
    this.isOptional = false,
    this.isKept = true,
    this.validator,
    this.focusNode,
    this.fillColor,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;

  /// The reader makes it up now, so a password manager can offer one.
  final bool isNew;

  final bool isOptional;

  /// Whether a password manager may fill it in and offer to save it.
  final bool isKept;

  /// What else is wrong with a password that is there.
  final FormFieldValidator<String>? validator;

  final FocusNode? focusNode;

  /// The one for a sheet when null.
  final Color? fillColor;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isHidden = true;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final onDone = SubmitFromKeyboard.from(context, widget);
    return HiddenFromCapture(
      isSecretShown: !_isHidden,
      child: TextFormField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        obscureText: _isHidden,
        autocorrect: false,
        enableSuggestions: false,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        enableIMEPersonalizedLearning: false,
        textInputAction: onDone == null ? .next : .done,
        onFieldSubmitted: onDone,
        autofillHints: widget.isKept
            ? [
                if (widget.isNew)
                  AutofillHints.newPassword
                else
                  AutofillHints.password,
              ]
            : null,
        inputFormatters: [
          FilteringTextInputFormatter.deny(RegExp(r'[\x00\r\n]')),
        ],
        validator: (password) => password!.isEmpty
            ? (widget.isOptional ? null : l10n.serverPasswordRequired)
            : widget.validator?.call(password),
        decoration: _decoration(
          context,
          label: widget.label,
          helper: widget.helper,
          fillColor: widget.fillColor,
          button: IconButton(
            tooltip: _isHidden
                ? l10n.serverShowPassword
                : l10n.serverHidePassword,
            icon: Icon(
              _isHidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
            onPressed: () => setState(() => _isHidden = !_isHidden),
          ),
        ),
      ),
    );
  }
}

/// A code from an email or an authenticator app.
class CodeField extends StatelessWidget {
  const new(this.controller, {super.key});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final onDone = SubmitFromKeyboard.from(context, this);
    return TextFormField(
      controller: controller,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      enableIMEPersonalizedLearning: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: onDone,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'[\s\x00-\x1f\x7f]')),
      ],
      style: Theme.of(context).textTheme.bodyLarge!.mono,
      validator: (code) => code!.isEmpty ? l10n.accountCodeRequired : null,
      decoration: _decoration(context, label: l10n.accountCode),
    );
  }
}

/// A choice between yes and no.
class SwitchField extends StatelessWidget {
  const new(
    this.label, {
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: value,
    onChanged: onChanged,
  );
}

/// Asks before a password goes over a link that others can read.
Future<bool> askToSendPlain(BuildContext context) {
  final l10n = L10n.of(context);
  return confirmDestructive(
    context,
    title: l10n.serverAskPlain,
    message: l10n.serverPlainPassword,
    action: l10n.serverSendPlain,
  );
}
