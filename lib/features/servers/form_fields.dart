import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

InputDecoration _decoration(
  BuildContext context, {
  required String label,
  String? hint,
  String? helper,
  Widget? button,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  helperText: helper,
  helperMaxLines: 5,
  errorMaxLines: 5,
  suffixIcon: button,
  fillColor: ObbyColors.of(context).pane,
  // The label stays inside of the field.
  border: UnderlineInputBorder(
    borderRadius: BorderRadius.circular(ObbyRadius.control),
    borderSide: BorderSide.none,
  ),
);

/// A field for words.
class LabeledField extends StatelessWidget {
  const new(this.controller, {required this.label, super.key});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    textInputAction: TextInputAction.next,
    decoration: _decoration(context, label: label),
  );
}

/// A field for what goes to a server as it is, such as a nick. It has no
/// spaces.
class NetworkField extends StatelessWidget {
  const new(
    this.controller, {
    required this.label,
    this.hint,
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
  final bool autofocus;
  final TextInputType? keyboardType;
  final String? autofillHint;
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: keyboardType,
    textInputAction: TextInputAction.next,
    autofillHints: [?autofillHint],
    inputFormatters: [
      FilteringTextInputFormatter.deny(RegExp(r'[\s\x00-\x1f\x7f]')),
      ...inputFormatters,
    ],
    style: Theme.of(context).textTheme.bodyLarge!.mono,
    onChanged: onChanged,
    validator: validator,
    decoration: _decoration(context, label: label, hint: hint),
  );
}

class PasswordField extends StatefulWidget {
  const new(this.controller, {required this.label, this.helper, super.key});

  final TextEditingController controller;
  final String label;
  final String? helper;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isHidden = true;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return TextFormField(
      controller: widget.controller,
      obscureText: _isHidden,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.password],
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'[\x00\r\n]')),
      ],
      validator: (password) =>
          password!.isEmpty ? l10n.serverPasswordRequired : null,
      decoration: _decoration(
        context,
        label: widget.label,
        helper: widget.helper,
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
    );
  }
}
