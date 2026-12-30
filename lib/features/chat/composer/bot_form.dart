import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/composer/bot_call.dart';
import 'package:obby_mobile/features/chat/composer/enter_key.dart';
import 'package:obby_mobile/features/chat/composer/suggestion_list.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// A field for each option of a bot command.
class BotForm extends StatefulWidget {
  new(
    this.call, {
    required this.session,
    required this.chat,
    required this.onRun,
    required this.onCancel,
  }) : super(key: ObjectKey(call));

  final BotCall call;
  final Session session;
  final String chat;
  final VoidCallback onRun;
  final VoidCallback onCancel;

  @override
  State<BotForm> createState() => _BotFormState();
}

class _BotFormState extends State<BotForm> {
  static const _most = 50;
  static const _mostShown = 4.5;

  BotCall get _call => widget.call;
  late final ValueListenable<List<Member>> _members = widget.session.membersOf(
    widget.chat,
  );

  /// The option whose suggestions the arrow keys moved in.
  String? _movedIn;

  @override
  void initState() {
    super.initState();
    _members.addListener(_ignore);
    WidgetsBinding.instance.addPostFrameCallback((_) => _call.focus());
  }

  @override
  void dispose() {
    _members.removeListener(_ignore);
    super.dispose();
  }

  /// The members are read only while somebody listens.
  static void _ignore() {}

  List<String> _suggestionsFor(BotOption option) {
    final typed = _call.textOf(option).text.toLowerCase();
    final all = switch (option) {
      BotOption(choices: [_, ...]) => option.choices,
      BotOption(kind: .boolean) => const ['yes', 'no'],
      BotOption(kind: .user) => _members.value.map(
        (member) => member.person.nick,
      ),
      BotOption(kind: .channel) =>
        widget.session.targets.value
            .where((target) => target.isChannel)
            .map((target) => target.name),
      BotOption(kind: .text || .integer || .number || .password) =>
        const <String>[],
    };
    final found = all
        .where((it) => it.toLowerCase().contains(typed))
        .take(_most)
        .toList();
    // Enter has to run a command whose last word is complete.
    return found.any((it) => it.toLowerCase() == typed) ? const [] : found;
  }

  /// Whether Enter picks a suggestion. An empty field needs the arrows first,
  /// because the option may stay empty.
  bool _picks(BotOption option) =>
      (_call.textOf(option).text.isNotEmpty || _movedIn == option.name) &&
      _suggestionsFor(option).isNotEmpty;

  void _goOn(int index) {
    if (index + 1 < _call.options.length) {
      _call.fields[_call.options[index + 1].name]!.focus.requestFocus();
    }
  }

  KeyEventResult _onKey(
    KeyEvent event,
    BotOption option,
    int index, {
    required VoidCallback pick,
  }) {
    if (event is! KeyDownEvent) return .ignored;
    switch (event.logicalKey) {
      case .escape:
        widget.onCancel();
      case _ when isEnter(event):
        _picks(option) ? pick() : widget.onRun();
      case .backspace when _call.textOf(option).text.isEmpty:
        index == 0
            ? widget.onCancel()
            : _call.fields[_call.options[index - 1].name]!.focus.requestFocus();
      case .arrowUp || .arrowDown:
        _movedIn = option.name;
        return .ignored;
      case _:
        return .ignored;
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      _buildHeader(context),
      for (final (index, option) in _call.options.indexed)
        _buildField(context, option, index),
    ],
  );

  Widget _buildHeader(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        const SizedBox(width: 16),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: shownName('/${_call.offered.typed}'),
                  style: text.labelLarge!.mono,
                ),
                if (_call.offered.command.description case final description?)
                  TextSpan(text: '  ${removeHidden(description)}'),
              ],
            ),
            maxLines: 1,
            overflow: .ellipsis,
            style: text.bodySmall,
          ),
        ),
        IconButton(
          tooltip: L10n.of(context).composerCancelCommand,
          color: ObbyColors.of(context).muted,
          icon: const Icon(Icons.close_rounded),
          onPressed: widget.onCancel,
        ),
      ],
    );
  }

  Widget _buildField(BuildContext context, BotOption option, int index) {
    final texts = L10n.of(context);
    final name = shownName(option.name);
    final isLast = index == _call.options.length - 1;
    final (:text, :focus) = _call.fields[option.name]!;
    return Autocomplete<String>(
      textEditingController: text,
      focusNode: focus,
      optionsViewOpenDirection: .up,
      optionsBuilder: (_) => _suggestionsFor(option),
      onSelected: (_) => _goOn(index),
      optionsViewBuilder: (context, onSelected, _) =>
          _buildSuggestions(context, option, onSelected),
      fieldViewBuilder: (context, text, focus, pick) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) => _onKey(event, option, index, pick: pick),
        child: TextField(
          controller: text,
          focusNode: focus,
          obscureText: option.kind == .password,
          enableIMEPersonalizedLearning: option.kind != .password,
          autocorrect: option.kind == .text,
          keyboardType: switch (option.kind) {
            .integer => const .numberWithOptions(signed: true),
            .number => const .numberWithOptions(signed: true, decimal: true),
            .text || .boolean || .user || .channel || .password => .text,
          },
          textInputAction: isLast ? .send : .next,
          onEditingComplete: () {
            if (_picks(option)) return pick();
            isLast ? widget.onRun() : _goOn(index);
          },
          onChanged: (_) {
            _movedIn = null;
            if (_call.problems.remove(option.name) != null) setState(() {});
          },
          decoration: InputDecoration(
            filled: false,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            labelText: option.required ? name : texts.composerOptional(name),
            hintText: option.description == null
                ? null
                : removeHidden(option.description!),
            errorText: switch (_call.problems[option.name]) {
              null => null,
              .missing => texts.composerFillIn,
              .notInteger => texts.composerWholeNumber,
              .notNumber => texts.composerNumber,
              .notBoolean => texts.composerYesOrNo,
              .notAChoice => texts.composerPickOne,
              .unknown => texts.composerInvalid,
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSuggestions(
    BuildContext context,
    BotOption option,
    ValueChanged<String> onSelected,
  ) {
    final colors = ObbyColors.of(context);
    final height = SuggestionRow.heightOf(context);
    final highlighted = AutocompleteHighlightedOption.of(context);
    return TextFieldTapRegion(
      child: Material(
        color: colors.chat,
        clipBehavior: .antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ObbyRadius.panel),
          side: BorderSide(color: colors.muted),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: _mostShown * height),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              children: [
                for (final (index, it) in _suggestionsFor(option).indexed)
                  _Suggestion(
                    it,
                    height: height,
                    isChosen: _picks(option) && index == highlighted,
                    onTap: () => onSelected(it),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const new(
    this.text, {
    required this.height,
    required this.isChosen,
    required this.onTap,
  });

  final String text;
  final double height;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (isChosen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context);
      });
    }
    return SizedBox(
      height: height,
      child: SuggestionRow(
        (title: '', detail: shownName(text), inserted: text),
        isChosen: isChosen,
        chosenColor: ObbyColors.of(context).raised,
        onTap: onTap,
      ),
    );
  }
}
