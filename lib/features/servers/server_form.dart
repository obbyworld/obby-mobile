import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/typed_address.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/form_fields.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Asks what we need to reach a new server, and saves it.
class ServerForm extends StatefulWidget {
  const new({
    required this.values,
    required this.secrets,
    required this.onSaved,
    this.link,
    this.name = '',
    super.key,
  });

  final ValueStore values;

  /// Gives null while the key store cannot be opened.
  final ValueGetter<SecretStore?> secrets;

  /// Hears the id of the new server.
  final ValueChanged<String> onSaved;

  /// The reader picked this server, so only who they are is left to ask.
  final ServerLink? link;
  final String name;

  @override
  State<ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends State<ServerForm> {
  static const _securePort = '6697';
  static const _plainPort = '6667';

  final _server = '${Session.newId()}';
  final _form = GlobalKey<FormState>();
  final _host = TextEditingController();
  final _port = TextEditingController(text: _securePort);
  final _name = TextEditingController();
  late final _nick = TextEditingController(text: _usualNick);
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _serverPassword = TextEditingController();
  bool _encrypts = true;
  bool _logsIn = false;
  bool _usesServerPassword = false;
  bool _isSaving = false;
  bool _hasFailed = false;

  /// The one of the last server, or a random one.
  String get _usualNick =>
      switch (widget.values.of(Setting.servers).value.lastOrNull) {
        final last? => widget.values.of(Setting.nick, server: last).value,
        null => 'user${100 + Random().nextInt(900)}',
      };

  @override
  void dispose() {
    for (final field in [
      _host,
      _port,
      _name,
      _nick,
      _account,
      _password,
      _serverPassword,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  /// A full address says the port and the encryption by itself.
  bool get _hasFullAddress => _host.text.contains('://');
  bool get _hasPort => typedAddress(_host.text)?.port != null;

  bool get _isPlain => switch (widget.link) {
    final link? => !link.isSecure,
    null => !(typedAddress(_host.text)?.isSecure ?? _encrypts),
  };

  void _setEncrypts(bool encrypts) => setState(() {
    _encrypts = encrypts;
    final (usual, other) = encrypts
        ? (_securePort, _plainPort)
        : (_plainPort, _securePort);
    if (_port.text == other) _port.text = usual;
  });

  Future<void> _connect() async {
    if (_isSaving || !_form.currentState!.validate()) return;
    final passwords = {
      if (_logsIn) SecretKind.accountPassword: _password.text,
      if (_usesServerPassword) SecretKind.serverPassword: _serverPassword.text,
    };
    final sendsPlain = _isPlain && passwords.isNotEmpty;
    if (sendsPlain && !await _askToSendPlain()) return;
    if (!mounted) return;
    setState(() {
      _isSaving = true;
      _hasFailed = false;
    });
    final isSaved = await _savePasswords(passwords);
    if (!mounted) return;
    if (!isSaved) {
      setState(() {
        _isSaving = false;
        _hasFailed = true;
      });
      return;
    }
    _save(sendsPlain: sendsPlain);
    Navigator.pop(context);
    widget.onSaved(_server);
  }

  Future<bool> _askToSendPlain() {
    final l10n = L10n.of(context);
    return confirmDestructive(
      context,
      title: l10n.serverAskPlain,
      message: l10n.serverPlainPassword,
      action: l10n.serverSendPlain,
    );
  }

  Future<bool> _savePasswords(Map<SecretKind, String> passwords) async {
    if (passwords.isEmpty) return true;
    final secrets = widget.secrets();
    if (secrets == null) return false;
    try {
      for (final MapEntry(key: kind, value: password) in passwords.entries) {
        await secrets.save(SecretId(_server, kind), Secret(password));
      }
      if (!mounted) await secrets.forgetServer(_server);
      return true;
    } on SecretException {
      return false;
    }
  }

  void _save({required bool sendsPlain}) {
    final typed = typedAddress(_host.text);
    final link = widget.link;
    final host = link?.host ?? typed!.host;
    final account = _account.text.trim();
    final nick = _nick.text.trim();
    final typedName = _name.text.trim();
    void set<T extends Object>(Setting<T> setting, T value) =>
        widget.values.of(setting, server: _server).value = value;
    set(Setting.serverName, link == null ? typedName : widget.name);
    set(Setting.host, host);
    set(Setting.port, link?.port ?? typed!.port ?? int.parse(_port.text));
    set(Setting.isSecure, !_isPlain);
    set(Setting.webSocketPath, typed?.webSocketPath ?? '');
    set(Setting.allowsPlainText, sendsPlain);
    set(Setting.nick, nick);
    if (_logsIn) set(Setting.account, account.isEmpty ? nick : account);
    final servers = widget.values.of(Setting.servers);
    servers.value = [...servers.value, _server];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final danger = text.bodySmall!.copyWith(
      color: ObbyColors.of(context).danger,
    );
    return Form(
      key: _form,
      child: AutofillGroup(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              ...switch (widget.link) {
                final link? => [
                  Text(
                    '${link.host}:${link.port}',
                    textDirection: TextDirection.ltr,
                    style: text.bodySmall!.mono,
                  ),
                ],
                null => _addressFields(l10n),
              },
              if (_isPlain) Text(l10n.serverPlain, style: danger),
              NetworkField(
                _nick,
                label: l10n.channelsNickname,
                autofillHint: AutofillHints.nickname,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp('[,!@*?:]')),
                  LengthLimitingTextInputFormatter(64),
                ],
                validator: (nick) =>
                    nick!.trim().isEmpty ? l10n.serverNickRequired : null,
              ),
              _Choice(
                l10n.serverLogIn,
                value: _logsIn,
                onChanged: (logsIn) => setState(() => _logsIn = logsIn),
              ),
              if (_logsIn) ...[
                ListenableBuilder(
                  listenable: _nick,
                  builder: (context, _) => NetworkField(
                    _account,
                    label: l10n.serverAccount,
                    hint: _nick.text,
                    autofillHint: AutofillHints.username,
                  ),
                ),
                PasswordField(_password, label: l10n.serverPassword),
              ],
              _Choice(
                l10n.serverUsePassword,
                value: _usesServerPassword,
                onChanged: (uses) => setState(() => _usesServerPassword = uses),
              ),
              if (_usesServerPassword)
                PasswordField(
                  _serverPassword,
                  label: l10n.serverServerPassword,
                  helper: l10n.serverPasswordHelp,
                ),
              if (_hasFailed)
                Semantics(
                  liveRegion: true,
                  child: Text(l10n.serverNotSaved, style: danger),
                ),
              FilledButton(
                onPressed: _isSaving ? null : _connect,
                child: Text(l10n.serverConnect),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _addressFields(L10n l10n) => [
    NetworkField(
      _host,
      label: l10n.serverHost,
      hint: 'irc.example.org',
      autofocus: true,
      keyboardType: TextInputType.url,
      onChanged: (_) => setState(() {}),
      validator: (host) => host!.trim().isEmpty
          ? l10n.serverHostRequired
          : typedAddress(host) == null
          ? l10n.serverHostWrong
          : null,
    ),
    if (!_hasFullAddress && !_hasPort)
      NetworkField(
        _port,
        label: l10n.serverPort,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        validator: (port) =>
            isPort(int.tryParse(port!) ?? 0) ? null : l10n.serverPortRequired,
      ),
    if (!_hasFullAddress)
      _Choice(l10n.serverEncrypt, value: _encrypts, onChanged: _setEncrypts),
    LabeledField(_name, label: l10n.serverName),
  ];
}

class _Choice extends StatelessWidget {
  const new(this.label, {required this.value, required this.onChanged});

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
