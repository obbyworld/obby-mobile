import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/profile/color_choice.dart';
import 'package:obby_mobile/features/profile/profile_field.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/avatar/person_name.dart';
import 'package:obby_mobile/ui/sheets/confirm_dialog.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';
import 'package:provider/provider.dart';

/// What the reader says about themselves on one server.
class ProfilePage extends StatefulWidget {
  const new(this.session, {required this.pictureBuilder, super.key});

  final Session session;
  final AvatarBuilder pictureBuilder;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static const _patience = Duration(seconds: 20);

  late final ValueStore _values = context.read();
  late final ValueListenable<Person?> _person;

  /// What the server knew when we last looked.
  final Map<ProfileField, String> _known = {};
  final Map<ProfileField, String> _problems = {};
  final Map<ProfileField, TextEditingController> _texts = {
    for (final field in ProfileField.values) field: TextEditingController(),
  };
  final Map<ProfileField, FocusNode> _focus = {
    for (final field in ProfileField.values) field: FocusNode(),
  };
  bool _isSaving = false;

  Session get _session => widget.session;

  /// How it was when we were last connected, so the reader can type on while
  /// we are not.
  late ClientState _state = _session.state.value;

  bool get _isConnected =>
      _session.state.value.phase == ConnectionPhase.registered;

  ValueNotifier<String> _saved(Setting<String> setting) =>
      _values.of(setting, server: _session.server);

  @override
  void initState() {
    super.initState();
    _person = _session.personOf(_state.me.nick)..addListener(_refresh);
    _session.state.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _session.state.removeListener(_refresh);
    _person.removeListener(_refresh);
    for (final field in ProfileField.values) {
      _texts[field]!.dispose();
      _focus[field]!.dispose();
    }
    super.dispose();
  }

  /// Another device of ours can change what the reader did not touch here.
  void _refresh() {
    if (_isConnected || _known.isEmpty) {
      _state = _session.state.value;
      for (final field in ProfileField.values) {
        final value = _valueOf(field).trim();
        final text = _texts[field]!;
        if (text.text == (_known[field] ?? '')) text.text = value;
        _known[field] = value;
      }
    }
    if (mounted) setState(() {});
  }

  String _valueOf(ProfileField field) {
    if (field != ProfileField.realName) return field.valueIn(_session);
    final known = canRename(_state) ? field.valueIn(_session) : '';
    return known.isEmpty ? _saved(Setting.realName).value : known;
  }

  String _typed(ProfileField field) => _texts[field]!.text.trim();

  List<ProfileField> get _edited => [
    for (final field in ProfileField.values)
      if (field.isOfferedIn(_state) && _typed(field) != _known[field]) field,
  ];

  Future<void> _save() async {
    final l10n = L10n.of(context);
    final edited = _edited;
    _problems.clear();
    for (final field in edited) {
      if (field.problemOf(_typed(field), _state, l10n) case final problem?) {
        _problems[field] = problem;
      }
    }
    if (_problems.isEmpty) {
      setState(() => _isSaving = true);
      for (final field in edited) {
        final problem = await _change(field, _typed(field), l10n);
        if (!mounted) return;
        if (problem != null) _problems[field] = problem;
      }
    }
    setState(() => _isSaving = false);
    if (_problems.isEmpty) return Navigator.pop(context);
    _focus[_problems.keys.first]!.requestFocus();
  }

  /// Why the server did not take [value], or null when it did.
  Future<String?> _change(ProfileField field, String value, L10n l10n) async {
    if (field.commandFor(value, _state) case final command?) {
      final answer = Completer<({String? refusal})>();
      final listening = _session.events.expand((events) => events).listen((
        event,
      ) {
        final heard = field.answerIn(event, value, _session, l10n);
        if (heard != null && !answer.isCompleted) answer.complete(heard);
      });
      _session.send(command);
      final (:refusal) = await answer.future.timeout(
        _patience,
        onTimeout: () => (refusal: l10n.accountNoAnswer),
      );
      unawaited(listening.cancel());
      if (refusal != null) return refusal;
    }
    if (field == ProfileField.nick) _saved(Setting.nick).value = value;
    if (field == ProfileField.realName) _saved(Setting.realName).value = value;
    return null;
  }

  Future<void> _askToLeave() async {
    if (await askToDiscard(context) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _edited.isEmpty,
    onPopInvokedWithResult: (hasLeft, _) {
      if (!hasLeft) unawaited(_askToLeave());
    },
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.profileEdit),
        actions: [
          TextButton(
            onPressed: _isConnected && !_isSaving && _edited.isNotEmpty
                ? () => unawaited(_save())
                : null,
            child: Text(l10n.channelsSave),
          ),
          const SizedBox(width: 8),
        ],
        bottom: _isSaving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 608),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: _fields(l10n),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _fields(L10n l10n) => [
    if (!_isConnected) ActionStrip(l10n.profileOffline),
    _preview(),
    _field(
      ProfileField.nick,
      label: l10n.channelsNickname,
      about: l10n.profileNickAbout,
      isTechnical: true,
    ),
    if (metadataIn(_state) == null && _isConnected)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.profileUnavailable),
        subtitle: Text(l10n.profileUnavailableAbout),
      )
    else if (metadataIn(_state) != null) ...[
      _field(ProfileField.displayName, label: l10n.profileDisplayName),
      _field(ProfileField.pronouns, label: l10n.profilePronouns),
      _field(
        ProfileField.status,
        label: l10n.profileStatus,
        hint: l10n.profileStatusHint,
      ),
      _field(
        ProfileField.homepage,
        label: l10n.profileHomepage,
        hint: 'https://example.com',
        isTechnical: true,
      ),
      _field(
        ProfileField.avatar,
        label: l10n.profileAvatar,
        about: l10n.profileAvatarAbout,
        hint: 'https://example.com/me.png',
        isTechnical: true,
      ),
      _field(
        ProfileField.color,
        label: l10n.profileColor,
        hint: '#5865f2',
        isTechnical: true,
      ),
      ColorChoice(
        chosen: chosenColor(_typed(ProfileField.color)),
        onChosen: (hex) => _set(ProfileField.color, hex),
      ),
    ],
    _field(
      ProfileField.realName,
      label: l10n.profileRealName,
      about: canRename(_state)
          ? l10n.profileRealNameAbout
          : l10n.profileRealNameLater,
    ),
    if (ProfileField.bot.isOfferedIn(_state)) _botRow(l10n),
  ];

  void _set(ProfileField field, String text) => setState(() {
    _texts[field]!.text = text;
    _problems.remove(field);
  });

  Widget _botRow(L10n l10n) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    focusNode: _focus[ProfileField.bot],
    title: Text(l10n.chatBot),
    subtitle: switch (_problems[ProfileField.bot]) {
      final problem? => Text(
        problem,
        style: TextStyle(color: ObbyColors.of(context).danger),
      ),
      null => Text(l10n.profileBotAbout),
    },
    value: _typed(ProfileField.bot).isNotEmpty,
    onChanged: _isSaving
        ? null
        : (isBot) => _set(ProfileField.bot, isBot ? 'on' : ''),
  );

  Widget _field(
    ProfileField field, {
    required String label,
    String? about,
    String? hint,
    bool isTechnical = false,
  }) => TextField(
    controller: _texts[field],
    focusNode: _focus[field],
    readOnly: _isSaving,
    autocorrect: !isTechnical,
    enableSuggestions: !isTechnical,
    textInputAction: TextInputAction.next,
    keyboardType: isTechnical ? TextInputType.url : null,
    inputFormatters: [
      FilteringTextInputFormatter.deny(
        RegExp(isTechnical ? r'[\s\x00-\x1f\x7f]' : r'[\x00-\x1f\x7f]'),
      ),
    ],
    style: isTechnical ? Theme.of(context).textTheme.bodyLarge!.mono : null,
    onChanged: (_) => setState(() => _problems.remove(field)),
    decoration: InputDecoration(
      labelText: label,
      border: labeledFieldBorder,
      hintText: hint,
      helperText: about,
      helperMaxLines: 5,
      errorText: _problems[field],
      errorMaxLines: 5,
    ),
  );

  Widget _preview() {
    final text = Theme.of(context).textTheme;
    final nick = _state.me.nick;
    final id = _session.fold(nick);
    final typed = shownName(_typed(ProfileField.displayName));
    final name = typed.isEmpty ? shownName(nick) : typed;
    return Row(
      spacing: 16,
      children: [
        ExcludeSemantics(
          child: CirclePicture(
            builder: widget.pictureBuilder,
            // An address that is still being typed would ask a wrong server.
            metadata: _state.me.metadata,
            fallback: IdentityCircle(id: id, name: name, size: 72),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: nameStyleOf(
                  context,
                  id: id,
                  chose: _typed(ProfileField.color),
                  surface: ObbyColors.of(context).chat,
                ).copyWith(fontSize: text.titleLarge!.fontSize),
              ),
              if (typed.isNotEmpty)
                Text(shownName(nick), style: text.bodySmall!.mono),
            ],
          ),
        ),
      ],
    );
  }
}
