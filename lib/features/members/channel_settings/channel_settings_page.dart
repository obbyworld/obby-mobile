import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/engine/channel_modes.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/members/asks.dart';
import 'package:obby_mobile/features/members/channel_settings/channel_fact.dart';
import 'package:obby_mobile/features/members/channel_settings/mask_list_page.dart';
import 'package:obby_mobile/features/members/channel_settings/mode_words.dart';
import 'package:obby_mobile/features/members/rights.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/sheets/edit_page.dart';
import 'package:obby_mobile/ui/sheets/form_fields.dart';
import 'package:obby_mobile/ui/sheets/sheet_column.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Everything about [channel] that can be changed. Those who do not run it see
/// its lists.
class ChannelSettingsPage extends StatefulWidget {
  const new(
    this.session,
    this.channel, {
    required this.pictureBuilder,
    super.key,
  });

  final Session session;
  final String channel;
  final AvatarBuilder pictureBuilder;

  @override
  State<ChannelSettingsPage> createState() => _ChannelSettingsPageState();
}

/// One thing in the form. Its text is empty while it is not set.
final class _Field {
  new(VoidCallback onEdited) {
    text.addListener(() {
      if (text.text == _last) return;
      _last = text.text;
      problem = null;
      onEdited();
    });
  }

  final TextEditingController text = TextEditingController();
  final FocusNode focus = FocusNode();
  String _last = '';

  /// What the server knew when we last looked.
  String known = '';
  String? problem;

  String get typed => text.text.trim();
  bool get isEdited => typed != known.trim();

  /// Somebody else can change what the reader did not touch here.
  void refresh(String value) {
    final isUntouched = !isEdited;
    known = value;
    if (isUntouched && text.text != value) text.text = value;
  }

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

class _ChannelSettingsPageState extends State<ChannelSettingsPage> {
  late final ValueListenable<TargetSummary?> _channel = widget.session.targetOf(
    widget.channel,
  );
  late final ValueListenable<List<Member>> _members = widget.session.membersOf(
    widget.channel,
  );
  late final Listenable _changes = Listenable.merge([
    _channel,
    _members,
    widget.session.state,
  ]);
  late final Map<ChannelFact, _Field> _facts = {
    for (final fact in ChannelFact.values) fact: _Field(_onEdited),
  };
  late final Map<NamedMode, _Field> _modes = {
    for (final mode in modesOf(_state))
      if (isInForm(mode, isStaff: _state.me.modes.contains('o')))
        mode: _Field(_onEdited),
  };
  late final _reason = _Field(_onEdited);
  final _advanced = ExpansibleController();
  bool _isSaving = false;

  ClientState get _state => widget.session.state.value;
  Iterable<_Field> get _fields => _facts.values.followedBy(_modes.values);

  bool get _isConnected => _state.phase == ConnectionPhase.registered;

  bool get _mayChange =>
      _isConnected &&
      runsChannel(
        _members.value,
        _state.me.nick,
        isupport: _state.isupport,
        fold: widget.session.fold,
      );

  @override
  void initState() {
    super.initState();
    _changes.addListener(_refresh);
    _refresh();
    widget.session.send(CommandRequestModes(channel: widget.channel));
  }

  @override
  void dispose() {
    _changes.removeListener(_refresh);
    for (final field in _fields) {
      field.dispose();
    }
    _reason.dispose();
    _advanced.dispose();
    super.dispose();
  }

  void _onEdited() {
    if (mounted) setState(() {});
  }

  void _refresh() {
    if (_channel.value case final channel?) {
      for (final MapEntry(key: fact, value: field) in _facts.entries) {
        field.refresh(fact.textIn(channel));
      }
      for (final MapEntry(key: mode, value: field) in _modes.entries) {
        field.refresh(mode.textIn(channel.modes, channel.namedModes));
      }
    }
    _onEdited();
  }

  Future<void> _save() async {
    final l10n = L10n.of(context);
    final facts = _facts.entries.where((it) => it.value.isEdited).toList();
    final modes = _modes.entries.where((it) => it.value.isEdited).toList();
    for (final field in _fields) {
      field.problem = null;
    }
    for (final MapEntry(key: fact, value: field) in facts) {
      field.problem = fact.problemOf(field.typed, _state, l10n);
    }
    if (_fields.every((it) => it.problem == null)) {
      setState(() => _isSaving = true);
      if (modes.isNotEmpty) await _saveModes(modes, l10n);
      for (final MapEntry(key: fact, value: field) in facts) {
        // The page is of the old name, where the rest is still to be changed.
        if (fact == .name && _fields.any((it) => it.problem != null)) continue;
        final (:worked, :event) = await fact.change(
          widget.session,
          widget.channel,
          field.typed,
          reason: _reason.typed,
        );
        if (!mounted) return;
        if (worked) {
          field.known = field.typed;
        } else {
          field.problem = failureText(event, l10n);
        }
      }
      if (!mounted) return;
    }
    setState(() => _isSaving = false);
    final wrong = _fields.where((it) => it.problem != null).firstOrNull;
    if (wrong == null) return Navigator.pop(context);
    if (_modes.entries.any(
      (it) => it.value.problem != null && _groupOf(it.key) != .basics,
    )) {
      _advanced.expand();
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    wrong.focus.requestFocus();
    if (wrong.focus.context case final place? when place.mounted) {
      await Scrollable.ensureVisible(place, alignment: 0.3);
    }
  }

  Future<void> _saveModes(
    List<MapEntry<NamedMode, _Field>> edited,
    L10n l10n,
  ) async {
    final wanted = {for (final it in edited) it.key: it.value.typed};
    final refused = await widget.session.changeModes(widget.channel, wanted);
    for (final MapEntry(key: mode, value: text) in wanted.entries) {
      if (refused.containsKey(mode)) continue;
      _modes[mode]!.known = text;
      if (mode.name == 'key') {
        widget.session.saveChannelKey(widget.channel, text);
      }
    }
    if (!mounted) return;
    for (final MapEntry(key: mode, value: event) in refused.entries) {
      _modes[mode]!.problem = event == null
          ? l10n.channelSettingsUnchanged
          : failureText(event, l10n);
    }
  }

  ModeGroup _groupOf(NamedMode mode) => wordsOf(mode, L10n.of(context)).group;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final channel = _channel.value;
    final mayChange = channel != null && _mayChange;
    // Everybody may change a topic that is not protected.
    final mayChangeTopic =
        mayChange ||
        channel != null && _isConnected && !channel.modes.containsKey('t');
    return EditPage(
      title: Text(l10n.channelSettings),
      isEdited: mayChangeTopic && _fields.any((it) => it.isEdited),
      isSaving: _isSaving,
      onSave: () => unawaited(_save()),
      children: channel == null
          ? [Text(l10n.channelSettingsGone)]
          : [
              _header(channel),
              for (final fact in ChannelFact.values)
                if (mayChange || mayChangeTopic && fact == .topic)
                  if (fact.isOfferedIn(_state)) _factField(fact, l10n),
              if (mayChange) ...[
                if (_facts[ChannelFact.name]!.isEdited)
                  _textField(_reason, label: l10n.moderationReason),
                _Heading(titleOf(.basics, l10n)),
                ..._group(.basics, l10n),
              ],
              Column(
                children: [
                  for (final mode in modesOf(_state).sortedBy(_placeOf))
                    if (mode.kind == .list && mode.letter != null)
                      _listRow(mode, l10n, mayChange),
                  if (mayChange &&
                      _modes.keys.any((it) => _groupOf(it) != .basics))
                    _advancedPart(l10n),
                ],
              ),
            ],
    );
  }

  Widget _header(TargetSummary channel) => Row(
    spacing: 16,
    children: [
      ExcludeSemantics(
        child: CirclePicture(
          builder: widget.pictureBuilder,
          // An address that is still being typed would ask a wrong server.
          metadata: channel.channelMetadata,
          fallback: IdentityCircle(
            id: widget.session.fold(channel.name),
            size: 56,
            icon: Icons.tag_rounded,
          ),
        ),
      ),
      Expanded(
        child: OneLine(
          shownName(channel.name),
          style: Theme.of(context).textTheme.titleLarge!.mono,
        ),
      ),
    ],
  );

  Widget _factField(ChannelFact fact, L10n l10n) => switch (fact) {
    .topic => _textField(
      _facts[fact]!,
      label: l10n.channelSettingsTopic,
      mostLines: 6,
    ),
    .displayName => _textField(
      _facts[fact]!,
      label: l10n.channelSettingsDisplayName,
    ),
    .avatar => _textField(
      _facts[fact]!,
      label: l10n.profileAvatar,
      hint: 'https://example.com/channel.png',
      isTechnical: true,
    ),
    .emoji => _textField(
      _facts[fact]!,
      label: l10n.channelSettingsEmoji,
      about: l10n.channelSettingsEmojiAbout,
      hint: 'https://example.com/emoji.json',
      isTechnical: true,
    ),
    .name => _textField(
      _facts[fact]!,
      label: l10n.channelSettingsName,
      about: l10n.channelSettingsNameAbout,
      isTechnical: true,
    ),
  };

  List<Widget> _group(ModeGroup group, L10n l10n) => [
    for (final MapEntry(key: mode, value: field) in _modes.entries)
      if (_groupOf(mode) == group) _modeField(mode, field, l10n),
    // Other rules against floods would go with it, so they stay in their field.
    if (group == .basics)
      if (_modes.entries.firstWhereOrNull((it) => it.key.name == floodMode)
          case MapEntry(value: final field)?
          when slownessIn(field.typed) != null)
        _slowMode(field, l10n),
  ];

  Widget _modeField(NamedMode mode, _Field field, L10n l10n) {
    final (group: _, :title, :about) = wordsOf(mode, l10n);
    return switch (mode.name) {
      _ when mode.kind == .flag => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        focusNode: field.focus,
        title: Text(title),
        subtitle: _about(about, field),
        value: field.typed.isNotEmpty,
        onChanged: _isSaving ? null : (isOn) => _set(field, isOn ? 'on' : ''),
      ),
      'key' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          PasswordField(
            field.text,
            focusNode: field.focus,
            fillColor: Theme.of(context).inputDecorationTheme.fillColor,
            label: title,
            helper: about,
            isOptional: true,
          ),
          if (field.problem case final problem?) FailureText(problem),
        ],
      ),
      floodProfileMode => _Choices(
        focus: field.focus,
        title: title,
        about: field.problem == null ? null : _about('', field),
        options: {
          '': l10n.channelFloodOff,
          ...floodProfiles(l10n),
          if (field.typed.isNotEmpty &&
              !floodProfiles(l10n).containsKey(field.typed))
            field.typed: shownName(field.typed),
        },
        chosen: field.typed,
        onChosen: (profile) => _set(field, profile),
      ),
      floodMode => _textField(
        field,
        label: title,
        hint: '[10j#R30,5m]:30',
        isTechnical: true,
      ),
      'limit' => _textField(
        field,
        label: title,
        about: about,
        hint: l10n.channelSettingsNoLimit,
        isTechnical: true,
        keyboard: TextInputType.number,
      ),
      _ => _textField(field, label: title, about: about, isTechnical: true),
    };
  }

  Widget _slowMode(_Field field, L10n l10n) {
    final current = slownessIn(field.typed);
    return _Choices(
      title: l10n.channelSlowMode,
      about: Text(l10n.channelSlowModeAbout),
      options: {
        for (final seconds in {
          0,
          5,
          10,
          30,
          60,
          300,
          900,
          ?current,
        }.sorted((a, b) => a.compareTo(b)))
          seconds: switch (seconds) {
            0 => l10n.channelFloodOff,
            _ when seconds % 60 == 0 => l10n.moderationMinutes(seconds ~/ 60),
            _ => l10n.channelSeconds(seconds),
          },
      },
      chosen: current,
      onChosen: (seconds) => _set(field, spellSlowness(seconds!)),
    );
  }

  Widget _advancedPart(L10n l10n) => ExpansionTile(
    controller: _advanced,
    maintainState: true,
    expansionAnimationStyle: AnimationStyle.noAnimation,
    title: Text(l10n.channelSettingsAdvanced),
    tilePadding: EdgeInsets.zero,
    shape: const Border(),
    childrenPadding: const EdgeInsets.only(top: 8),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final group in ModeGroup.values)
        if (group != .basics)
          if (_group(group, l10n) case final fields when fields.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [_Heading(titleOf(group, l10n)), ...fields],
              ),
            ),
    ],
  );

  /// Servers list them in any order.
  static num _placeOf(NamedMode list) => switch (list.name) {
    'ban' => 0,
    'banex' => 1,
    'invex' => 2,
    _ => 3,
  };

  Widget _listRow(NamedMode list, L10n l10n, bool mayChange) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(maskWordsOf(list, l10n).title),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MaskListPage(
          widget.session,
          widget.channel,
          list,
          mayChange: mayChange,
        ),
      ),
    ),
  );

  void _set(_Field field, String text) => field.text.text = text;

  Widget? _about(String about, _Field field) => switch (field.problem) {
    final problem? => FailureText(problem),
    null when about.isEmpty => null,
    null => Text(about),
  };

  Widget _textField(
    _Field field, {
    required String label,
    String about = '',
    String? hint,
    int mostLines = 1,
    bool isTechnical = false,
    TextInputType? keyboard,
  }) => TextField(
    controller: field.text,
    focusNode: field.focus,
    readOnly: _isSaving,
    minLines: 1,
    maxLines: mostLines,
    autocorrect: !isTechnical,
    enableSuggestions: !isTechnical,
    textInputAction: TextInputAction.next,
    keyboardType: keyboard ?? (isTechnical ? TextInputType.url : .text),
    inputFormatters: [
      if (isTechnical)
        FilteringTextInputFormatter.deny(RegExp(r'[\s\x00-\x1f\x7f]'))
      else
        FilteringTextInputFormatter.deny(
          RegExp(r'[\x00\r\n]+'),
          replacementString: ' ',
        ),
    ],
    style: isTechnical ? Theme.of(context).textTheme.bodyLarge!.mono : null,
    textDirection: isTechnical ? TextDirection.ltr : null,
    textAlign: isTechnical ? technicalAlign(context) : .start,
    decoration: InputDecoration(
      labelText: label,
      border: labeledFieldBorder,
      hintText: hint,
      helperText: about.isEmpty ? null : about,
      helperMaxLines: 20,
      errorText: field.problem,
      errorMaxLines: 5,
    ),
  );
}

class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

/// A few values to pick one of.
class _Choices<T> extends StatelessWidget {
  const new({
    required this.title,
    required this.about,
    required this.options,
    required this.chosen,
    required this.onChosen,
    this.focus,
  });

  final String title;
  final Widget? about;
  final Map<T, String> options;
  final T chosen;
  final ValueChanged<T> onChosen;
  final FocusNode? focus;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Focus(
        focusNode: focus,
        skipTraversal: true,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: about,
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final MapEntry(key: value, value: name) in options.entries)
            ChoiceChip(
              label: Text(name, maxLines: 3, softWrap: true),
              selected: value == chosen,
              onSelected: (_) => onChosen(value),
            ),
        ],
      ),
    ],
  );
}
