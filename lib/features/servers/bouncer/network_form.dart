import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Adds a network to the bouncer of [session], or changes [network].
class NetworkForm extends StatefulWidget {
  const new({
    required this.session,
    required this.isSecure,
    this.network,
    this.onDelete,
    super.key,
  });

  final Session session;

  /// Whether our own connection to the bouncer is encrypted.
  final bool isSecure;
  final BouncerNetwork? network;
  final VoidCallback? onDelete;

  @override
  State<NetworkForm> createState() => _NetworkFormState();
}

class _NetworkFormState extends State<NetworkForm>
    with SheetForm, AccountRequests {
  late final Map<String, TextEditingController> _fields = {
    for (final name in const [
      'name',
      'host',
      'port',
      'nickname',
      'username',
      'realname',
    ])
      name: TextEditingController(text: _before[name]),
  };
  final _password = TextEditingController();
  late bool _encrypts = _before['tls'] != '0';

  @override
  Session get session => widget.session;

  Map<String, String> get _before => widget.network?.attributes ?? const {};

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    _password.dispose();
    super.dispose();
  }

  /// The bouncer encrypts unless it is told otherwise.
  Map<String, String> get _changes => {
    for (final MapEntry(:key, value: field) in _fields.entries)
      if (field.text.trim() case final text when text != (_before[key] ?? ''))
        key: text,
    if (_encrypts != (_before['tls'] != '0')) 'tls': _encrypts ? '1' : '0',
    if (_password.text.isNotEmpty) 'pass': _password.text,
  };

  Future<void> _submit() async {
    final attributes = _changes;
    if (attributes.isEmpty) return closeSheet();
    if (_password.text.isNotEmpty &&
        !(_encrypts && widget.isSecure) &&
        !await askToSendPlain(context)) {
      return;
    }
    if (!mounted) return;
    final id = widget.network?.id;
    final answer = await ask(
      CommandManageBouncer(
        request: id == null
            ? BouncerRequestAdd(attributes: attributes)
            : BouncerRequestChange(id: id, attributes: attributes),
      ),
      (event) =>
          event is ObbyEventBouncerNetworkChanged &&
          (id == null
              ? event.network.attributes['host'] == attributes['host']
              : event.network.id == id),
    );
    if (answer != null && mounted) closeSheet();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    NetworkField field(String name, String label) =>
        NetworkField(_fields[name]!, label: label);
    return SheetColumn(
      action: widget.network == null ? l10n.bouncerAdd : l10n.channelsSave,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: _submit,
      others: [
        if (widget.onDelete case final onDelete?)
          TextButton(
            onPressed: isWaiting ? null : onDelete,
            child: Text(l10n.bouncerRemove),
          ),
      ],
      children: [
        LabeledField(_fields['name']!, label: l10n.serverName),
        NetworkField(
          _fields['host']!,
          label: l10n.serverHost,
          hint: 'irc.example.org',
          keyboardType: TextInputType.url,
          validator: (host) => host!.isEmpty ? l10n.serverHostRequired : null,
        ),
        NetworkField(
          _fields['port']!,
          label: l10n.serverPort,
          hint: _encrypts ? '6697' : '6667',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        SwitchField(
          l10n.serverEncrypt,
          value: _encrypts,
          onChanged: (encrypts) => setState(() => _encrypts = encrypts),
        ),
        field('nickname', l10n.channelsNickname),
        field('username', l10n.bouncerUsername),
        LabeledField(_fields['realname']!, label: l10n.serverRealName),
        PasswordField(
          _password,
          label: l10n.serverServerPassword,
          helper: widget.network == null
              ? l10n.serverPasswordHelp
              : l10n.serverPasswordKeep,
          isOptional: true,
        ),
      ],
    );
  }
}
