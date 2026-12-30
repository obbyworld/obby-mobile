import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/servers/account/account_form.dart';
import 'package:obby_mobile/features/servers/form_fields.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows what else a login to our account needs besides the password.
class TwoFactorSheet extends StatefulWidget {
  const new({required this.session, super.key});

  final Session session;

  @override
  State<TwoFactorSheet> createState() => _TwoFactorSheetState();
}

class _TwoFactorSheetState extends State<TwoFactorSheet> with AccountRequests {
  late final StreamSubscription<void> _events;
  final _name = TextEditingController();
  final _code = TextEditingController();
  final Map<String, TwoFactorUpdateCredential> _credentials = {};

  /// Null until the server told us.
  bool? _isEnabled;
  bool _isListed = false;

  /// The secret of the authenticator app that we add.
  String? _secret;
  bool _isDisabling = false;

  @override
  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    _events = session.events.expand((events) => events).listen((event) {
      if (event case ObbyEventTwoFactor(:final update)) {
        setState(() => _onUpdate(update));
      }
    });
    session.send(const CommandManageTwoFactor(request: TwoFactorRequestList()));
    unawaited(_request(const TwoFactorRequestStatus()));
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  void _onUpdate(TwoFactorUpdate update) {
    switch (update) {
      case TwoFactorUpdateStatus(:final enabled):
        _isEnabled = enabled;
        _isDisabling = false;
        _code.clear();
      case TwoFactorUpdateCredential(:final id):
        _isListed = true;
        _credentials[id] = update;
      case TwoFactorUpdateNoCredentials():
        _isListed = true;
        _credentials.clear();
      case TwoFactorUpdateChallenge(kind: .totp, :final data):
        _secret = _secretOf(data);
      case TwoFactorUpdateAdded():
        _secret = null;
        _name.clear();
        _code.clear();
        session.send(
          const CommandManageTwoFactor(request: TwoFactorRequestList()),
        );
      case TwoFactorUpdateRemoved(:final id):
        _credentials.remove(id);
      case TwoFactorUpdateChallenge() || TwoFactorUpdateAlreadyLinked():
    }
  }

  static String? _secretOf(String challenge) {
    try {
      return switch (jsonDecode(challenge)) {
        {'secret': final String secret} => secret,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Future<ObbyEvent?> _request(TwoFactorRequest request) => ask(
    CommandManageTwoFactor(request: request),
    (event) =>
        event is ObbyEventTwoFactor &&
        event.update is! TwoFactorUpdateCredential &&
        event.update is! TwoFactorUpdateNoCredentials,
  );

  Future<void> _remove(TwoFactorUpdateCredential credential) async {
    final l10n = L10n.of(context);
    final agreed = await confirmDestructive(
      context,
      title: l10n.twoFactorAskRemove(shownName(credential.name)),
      message: l10n.twoFactorRemoveHelp,
      action: l10n.twoFactorRemove,
    );
    if (!agreed || !mounted) return;
    await _request(TwoFactorRequestRemove(id: credential.id));
  }

  void _setEnabled(bool enabled) {
    if (enabled) return unawaited(_request(const TwoFactorRequestEnable()));
    setState(() {
      _isDisabling = true;
      failure = null;
      _code.clear();
    });
  }

  void _leaveForm() => setState(() {
    _isDisabling = false;
    _secret = null;
    failure = null;
    _code.clear();
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final back = [
      TextButton(
        onPressed: isWaiting ? null : _leaveForm,
        child: Text(l10n.accountBack),
      ),
    ];
    if (_secret case final secret?) {
      return AccountForm(
        key: const ValueKey('add'),
        action: l10n.accountVerify,
        isWaiting: isWaiting,
        failure: failure,
        others: back,
        onSubmit: () => unawaited(
          _request(
            TwoFactorRequestConfirmTotp(name: _name.text, code: _code.text),
          ),
        ),
        children: [
          Text(l10n.twoFactorEnterSecret),
          SelectableText(
            secret,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge!.mono,
          ),
          NetworkField(
            _name,
            label: l10n.twoFactorName,
            validator: (name) =>
                name!.isEmpty ? l10n.twoFactorNameRequired : null,
          ),
          CodeField(_code),
        ],
      );
    }
    if (_isDisabling) {
      return AccountForm(
        key: const ValueKey('disable'),
        action: l10n.twoFactorDisable,
        isWaiting: isWaiting,
        failure: failure,
        others: back,
        onSubmit: () => unawaited(
          _request(TwoFactorRequestDisable(kind: .totp, proof: _code.text)),
        ),
        children: [Text(l10n.twoFactorDisableHelp), CodeField(_code)],
      );
    }
    final isEnabled = _isEnabled;
    final isLast = _credentials.length == 1 && isEnabled != false;
    return AccountForm(
      key: const ValueKey('list'),
      action: l10n.twoFactorAdd,
      isWaiting: isWaiting,
      failure: failure,
      onSubmit: () => unawaited(_request(const TwoFactorRequestEnrolTotp())),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.twoFactorEnable),
          value: isEnabled ?? false,
          onChanged: isEnabled == null || isWaiting || _credentials.isEmpty
              ? null
              : _setEnabled,
        ),
        if (_isListed && _credentials.isEmpty) Text(l10n.twoFactorEmpty),
        for (final credential in _credentials.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (credential.kind) {
              .totp => Icons.phonelink_lock_rounded,
              .passkey => Icons.key_rounded,
              .provider => Icons.link_rounded,
              .certificate => Icons.badge_outlined,
            }),
            title: Text(shownName(credential.name)),
            subtitle: Text(switch (credential.kind) {
              .totp => l10n.twoFactorApp,
              .passkey => l10n.twoFactorPasskey,
              .provider => l10n.twoFactorProvider,
              .certificate => l10n.twoFactorCertificate,
            }),
            trailing: IconButton(
              tooltip: l10n.twoFactorRemove,
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: isLast || isWaiting
                  ? null
                  : () => unawaited(_remove(credential)),
            ),
          ),
        if (isLast)
          Text(
            l10n.twoFactorLast,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}
