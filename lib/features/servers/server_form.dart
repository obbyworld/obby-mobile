import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_reader.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/links/typed_address.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/form_fields.dart';
import 'package:obby_mobile/features/servers/history_choice.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A server we have, and what the form has to know of it.
typedef SavedServer = ({
  String id,
  bool hasServerPassword,
  HistoryReader history,
});

/// Hears the id of a server that has to connect with what changed, and where
/// the saved chats are that go along, by the server they belong to.
typedef OnServerSaved = void Function(
  String server, {
  required Map<String, NetworkKey> historyFrom,
});

/// Asks what we need to reach a server, and saves it.
class ServerForm extends StatefulWidget {
  const new({
    required this.values,
    required this.secrets,
    required this.onSaved,
    this.saved,
    this.picked,
    this.name = '',
    this.link,
    super.key,
  });

  final ValueStore values;

  /// Gives null while the key store cannot be opened.
  final ValueGetter<SecretStore?> secrets;

  final OnServerSaved onSaved;

  /// The server to change, or null for a new one.
  final SavedServer? saved;

  /// The reader picked this server, so only who they are is left to ask.
  final ServerLink? picked;
  final String name;

  /// What somebody proposes, for the reader to change.
  final ServerLink? link;

  @override
  State<ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends State<ServerForm> with SheetForm {
  static const _securePort = '6697';
  static const _plainPort = '6667';

  late final String _server = widget.saved?.id ?? '${Session.newId()}';
  final _form = GlobalKey<FormState>();
  late final _host = TextEditingController(
    text: widget.link?.host ?? _savedAddress,
  );
  late final _port = TextEditingController(
    text: widget.saved == null ? _newPort : '${_of(Setting.port).value}',
  );
  late final _name = TextEditingController(text: _of(Setting.serverName).value);
  late final _nick = TextEditingController(
    text: widget.saved == null ? _newNick : _of(Setting.nick).value,
  );
  late final _realName = TextEditingController(
    text: _of(Setting.realName).value,
  );
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _serverPassword = TextEditingController();
  late bool _encrypts = _of(Setting.isSecure).value;
  bool _logsIn = false;
  late final Set<String> _channels = {...?widget.link?.channels};
  late bool _usesServerPassword = widget.saved?.hasServerPassword ?? false;
  bool _hasFailed = false;

  ValueNotifier<T> _of<T extends Object>(Setting<T> setting) =>
      widget.values.of(setting, server: _server);

  String get _savedAddress {
    final host = _of(Setting.host).value;
    final webSocketPath = _of(Setting.webSocketPath).value;
    return webSocketPath.isEmpty
        ? host
        : '${_of(Setting.isSecure).value ? 'wss' : 'ws'}://'
              '${host.contains(':') ? '[$host]' : host}'
              ':${_of(Setting.port).value}$webSocketPath';
  }

  /// We offer encryption first, also when the link does not.
  String get _newPort => switch (widget.link) {
    ServerLink(:final port) when '$port' != _plainPort => '$port',
    _ => _securePort,
  };

  String get _newNick => switch (widget.link) {
    ServerLink(:final nick) when nick.isNotEmpty => nick,
    _ => _usualNick,
  };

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
      _realName,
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

  bool get _isPlain => switch (widget.picked) {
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

  ({String host, int port, String webSocketPath}) get _address {
    if (widget.picked case final link?) {
      return (host: link.host, port: link.port, webSocketPath: '');
    }
    final typed = typedAddress(_host.text)!;
    return (
      host: typed.host,
      port: typed.port ?? int.parse(_port.text),
      webSocketPath: typed.webSocketPath,
    );
  }

  String get _newAddress {
    final (:host, :port, :webSocketPath) = _address;
    return addressOf(host: host, port: port, webSocketPath: webSocketPath);
  }

  String get _oldAddress => networkOf(widget.values, _server).address;

  /// Whether saved secrets go to another address or lose their encryption.
  Future<bool> _exposesSecrets(SecretStore secrets) async {
    final turnsPlain = _isPlain && _of(Setting.isSecure).value;
    if (_newAddress == _oldAddress && !turnsPlain) return false;
    for (final server in [_server, ...networksOf(widget.values, _server)]) {
      if (await secrets.hasAny(server, address: _oldAddress)) return true;
    }
    return false;
  }

  Future<void> _submit() async {
    if (_form.currentState!.validate()) await once(_askAndSave);
  }

  Future<void> _askAndSave() async {
    setState(() => _hasFailed = false);
    try {
      await _saveOnceAgreed();
    } on SecretException {
      if (mounted) setState(() => _hasFailed = true);
    }
  }

  Future<void> _saveOnceAgreed() async {
    final secrets = widget.secrets();
    // Whether the reader agreed before to send secrets there.
    final hasAgreed =
        _of(Setting.allowsPlainText).value && _newAddress == _oldAddress;
    final typesPassword = _logsIn || _usesServerPassword;
    var takesSecrets = true;
    var allowsPlainText = _isPlain && hasAgreed;
    if (widget.saved != null &&
        secrets != null &&
        await _exposesSecrets(secrets)) {
      if (!mounted) return;
      final l10n = L10n.of(context);
      final agrees = await askEither(
        context,
        title: l10n.serverAskSend(shownName(_newAddress)),
        message: _isPlain ? l10n.serverPlain : null,
        no: l10n.serverLeaveOut,
        yes: _isPlain ? l10n.serverSendPlain : l10n.serverSend,
      );
      if (agrees == null) return;
      takesSecrets = agrees;
      allowsPlainText = _isPlain && agrees;
    } else if (_isPlain && !hasAgreed && typesPassword) {
      if (!mounted || !await askToSendPlain(context)) return;
      allowsPlainText = true;
    }
    if (!mounted) return;
    final historyFrom = await switch (widget.saved) {
      null => Future.syncValue(const <String, NetworkKey>{}),
      final saved => askToMoveHistory(
        context,
        _server,
        (from) => (
          address: _newAddress,
          login: from.login,
          bouncerNetwork: from.bouncerNetwork,
        ),
        values: widget.values,
        history: saved.history,
      ),
    };
    if (historyFrom == null || !mounted) return;
    await _saveSecrets(secrets, takesSecrets: takesSecrets);
    if (!mounted) return;
    final isChanged = _save(allowsPlainText: allowsPlainText);
    closeSheet();
    if (isChanged) widget.onSaved(_server, historyFrom: historyFrom);
  }

  bool get _dropsServerPassword =>
      !_usesServerPassword && (widget.saved?.hasServerPassword ?? false);

  Future<void> _saveSecrets(
    SecretStore? secrets, {
    required bool takesSecrets,
  }) async {
    final (from, to) = (_oldAddress, _newAddress);
    final passwords = {
      if (_logsIn) SecretKind.accountPassword: _password.text,
      if (_usesServerPassword && _serverPassword.text.isNotEmpty)
        SecretKind.serverPassword: _serverPassword.text,
    };
    final moves = widget.saved != null && takesSecrets && from != to;
    if (passwords.isEmpty && !_dropsServerPassword && !moves) return;
    if (secrets == null) throw const SecretException(.unavailable);
    try {
      if (_dropsServerPassword) {
        await secrets.delete(SecretId(_server, .serverPassword, address: from));
      }
      if (moves) {
        for (final server in [_server, ...networksOf(widget.values, _server)]) {
          await secrets.move(server, from: from, to: to);
        }
      }
      for (final MapEntry(key: kind, value: password) in passwords.entries) {
        await secrets.save(
          SecretId(_server, kind, address: to),
          Secret(password),
          replaceLost: true,
        );
      }
      if (!mounted) await _forgetUnsaved(secrets);
    } on SecretException {
      await _forgetUnsaved(secrets);
      rethrow;
    }
  }

  /// Nothing would ever delete the password of a server that is on no list.
  Future<void> _forgetUnsaved(SecretStore secrets) async {
    if (widget.saved != null) return;
    try {
      await secrets.forgetServer(_server);
    } on SecretException {
      // The next try starts with the same names.
    }
  }

  /// Says whether the connection needs what changed.
  bool _save({required bool allowsPlainText}) {
    final (:host, :port, :webSocketPath) = _address;
    final account = _account.text.trim();
    final nick = _nick.text.trim();
    var isChanged =
        widget.saved == null ||
        _dropsServerPassword ||
        _usesServerPassword && _serverPassword.text.isNotEmpty;
    void set<T extends Object>(Setting<T> setting, T value) {
      if (_of(setting).value == value) return;
      _of(setting).value = value;
      isChanged = true;
    }

    _of(Setting.serverName).value = widget.picked == null
        ? _name.text.trim()
        : widget.name;
    set(Setting.host, host);
    set(Setting.port, port);
    set(Setting.isSecure, !_isPlain);
    set(Setting.webSocketPath, webSocketPath);
    set(Setting.allowsPlainText, allowsPlainText);
    set(Setting.nick, nick);
    set(Setting.realName, _realName.text.trim());
    if (_logsIn) set(Setting.account, account.isEmpty ? nick : account);
    if (widget.saved == null) {
      _of(Setting.joinedChannels).value = [..._channels];
      final servers = widget.values.of(Setting.servers);
      servers.value = [...servers.value, _server];
    }
    return isChanged;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final danger = text.bodySmall!.copyWith(
      color: ObbyColors.of(context).danger,
    );
    final warning = _isPlain ? Text(l10n.serverPlain, style: danger) : null;
    return Form(
      key: _form,
      child: AutofillGroup(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              ...switch (widget.picked) {
                final link? => [
                  Text(
                    '${link.host}:${link.port}',
                    textDirection: TextDirection.ltr,
                    style: text.bodySmall!.mono,
                  ),
                  ?warning,
                ],
                null => _addressFields(l10n, warning),
              },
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
              if (widget.link case final link?) ..._linkFields(l10n, link),
              if (widget.saved == null)
                SwitchField(
                  l10n.serverLogIn,
                  value: _logsIn,
                  onChanged: (logsIn) => setState(() => _logsIn = logsIn),
                )
              else
                LabeledField(_realName, label: l10n.serverRealName),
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
              SwitchField(
                l10n.serverUsePassword,
                value: _usesServerPassword,
                onChanged: (uses) => setState(() => _usesServerPassword = uses),
              ),
              if (_usesServerPassword)
                PasswordField(
                  _serverPassword,
                  label: l10n.serverServerPassword,
                  helper: widget.saved?.hasServerPassword ?? false
                      ? l10n.serverPasswordKeep
                      : l10n.serverPasswordHelp,
                  isOptional: widget.saved?.hasServerPassword ?? false,
                ),
              if (_hasFailed)
                Semantics(
                  liveRegion: true,
                  child: Text(l10n.serverNotSaved, style: danger),
                ),
              FilledButton(
                onPressed: isWaiting ? null : _submit,
                child: Text(
                  widget.saved == null ? l10n.serverConnect : l10n.channelsSave,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _linkFields(L10n l10n, ServerLink link) => [
    if (link.channels.isNotEmpty)
      Wrap(
        spacing: 8,
        children: [
          for (final channel in link.channels)
            FilterChip(
              label: Text(shownName(channel), style: const TextStyle().mono),
              selected: _channels.contains(channel),
              onSelected: (joins) => setState(
                () =>
                    joins ? _channels.add(channel) : _channels.remove(channel),
              ),
            ),
        ],
      ),
    if (link.hasPassword)
      Text(
        l10n.serverLinkPassword,
        style: Theme.of(context).textTheme.bodySmall,
      ),
  ];

  List<Widget> _addressFields(L10n l10n, Widget? warning) => [
    NetworkField(
      _host,
      label: l10n.serverHost,
      hint: 'irc.example.org',
      autofocus: widget.saved == null && widget.link == null,
      keyboardType: TextInputType.url,
      onChanged: (_) => setState(() {}),
      validator: (host) => host!.trim().isEmpty
          ? l10n.serverHostRequired
          : host.contains('?')
          ? l10n.serverHostQuery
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
    // The warning belongs to the switch, so it stands closer to it.
    if (!_hasFullAddress || warning != null)
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_hasFullAddress)
            SwitchField(
              l10n.serverEncrypt,
              value: _encrypts,
              onChanged: _setEncrypts,
            ),
          if (warning != null)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: warning),
        ],
      ),
    LabeledField(_name, label: l10n.serverName),
  ];
}
